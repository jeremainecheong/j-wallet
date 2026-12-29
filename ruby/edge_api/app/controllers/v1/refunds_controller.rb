# frozen_string_literal: true

module V1
  # POST /v1/orders/:order_id/refunds, GET /v1/orders/:order_id/refunds,
  # GET /v1/refunds/:id. A refund returns part or all of an order's captured
  # payment. Wallet refunds succeed at once; card refunds start pending and
  # RefundWorkflow sends them to Stripe (listen for refund events or poll).
  # A split order (wallet + card) is refunded card leg first, then wallet
  # leg; a refund that spans both returns the first refund with the other in
  # related_refunds.
  class RefundsController < BaseController
    self.write_permission = "payments.manage"

    def index
      order = paid_order!(params[:order_id])
      page = CoreClient.refunds.list_refunds(V1::ListRefundsRequest.new(order_id: order.id), deadline: CoreClient.deadline)
      render json: { object: "list", url: v1_order_refunds_path(params[:order_id]), has_more: false,
                     data: page.refunds.map { |refund| versioned(RefundPresenter.call(refund)) },
                     remaining: page.remaining.amount_minor }
    end

    def show
      refund = CoreClient.refunds.get_refund(V1::GetRefundRequest.new(id: params[:id].to_s), deadline: CoreClient.deadline).refund
      unless refund.merchant_id == merchant_id
        raise api_error(404, "invalid_request_error", "resource_missing", "refund #{params[:id]} not found", param: "id")
      end

      render_resource(RefundPresenter.call(refund))
    end

    # amount (optional, minor units; default: everything not yet refunded), reason.
    def create
      order = paid_order!(params[:order_id])
      amount = integer_param(:amount, required: false)
      request = V1::CreateRefundRequest.new(
        idempotency:, order_id: order.id, reason: params[:reason].to_s,
        amount: amount && V1::Money.new(amount_minor: amount, currency: order.amount.currency)
      )
      created = CoreClient.refunds.create_refund(request, deadline: CoreClient.deadline)
      refunds = created.refunds.to_a.presence || [created.refund]
      # After core committed: a failed start is a 503, and the merchant's
      # retry with the same key replays the refunds and starts them again.
      refunds.each { |refund| RefundWorkflows.start(refund) if RefundWorkflows.needs_workflow?(refund) }
      first, *others = refunds.map { |refund| RefundPresenter.call(refund) }
      first["related_refunds"] = others if others.any?
      render_resource(first)
    end

    private

    def paid_order!(order_id)
      order = own_order!(order_id)
      return order if order.payment_id.present?

      raise api_error(409, "invalid_request_error", "order_not_refundable",
                      "order #{order_id} has no captured payment; void an authorization instead", param: "order_id")
    end
  end
end
