# frozen_string_literal: true

module V1
  # Orders and their card payments (confirm, capture, void, card_payment).
  class OrdersController < BaseController
    self.write_permission = "payments.manage"

    INTENTS = { "capture" => :ORDER_INTENT_CAPTURE, "authorize" => :ORDER_INTENT_AUTHORIZE }.freeze

    def index
      page = paged do |cursor|
        request = V1::ListOrdersRequest.new(merchant_id:, payment_link_id: params[:payment_link].to_s, **cursor)
        CoreClient.orders.list_orders(request, deadline: CoreClient.deadline)
      end
      render_list(v1_orders_path, page.orders.map { |order| OrderPresenter.call(order) }, has_more: page.has_more)
    end

    def show
      render_resource(OrderPresenter.call(own_order!(params[:id])))
    end

    def create
      request = V1::CreateOrderRequest.new(
        idempotency:, merchant_id:, intent: intent_param,
        amount: V1::Money.new(amount_minor: integer_param(:amount), currency: currency_param),
        **(SharedDemo.on? ? { merchant_reference: SharedDemo::REFERENCE } : buyer_facing_params)
      )
      order = CoreClient.orders.create_order(request, deadline: CoreClient.deadline).order
      render_resource(OrderPresenter.call(order))
    end

    # Pays the order by card with a Stripe payment method (test tokens such as
    # pm_card_visa). CAPTURE orders are captured at once; AUTHORIZE orders stop
    # at authorized until captured or voided. The outcome arrives
    # asynchronously: poll card_payment or listen for order.completed.
    def confirm
      order = own_order!(params[:id])
      payment_method = params[:payment_method].to_s
      if payment_method.empty?
        raise api_error(400, "invalid_request_error", "parameter_missing", "payment_method is required", param: "payment_method")
      end

      attempt = CoreClient.card_payments.start_card_payment(
        V1::StartCardPaymentRequest.new(idempotency:, order_id: order.id, stripe_payment_method_id: payment_method),
        deadline: CoreClient.deadline
      ).attempt
      PaymentWorkflows.start(attempt)
      render_resource(CardPaymentPresenter.call(attempt))
    end

    # Captures an authorized AUTHORIZE order in full.
    def capture
      order = own_order!(params[:id])
      captured = CoreClient.orders.capture_order(V1::CaptureOrderRequest.new(idempotency:, order_id: order.id),
                                                 deadline: CoreClient.deadline)
      render_resource(CardPaymentPresenter.call(signal_attempt(captured.payment_attempt_id, :capture, {})))
    end

    # Releases an AUTHORIZE order's authorization and voids the order.
    def void
      order = own_order!(params[:id])
      attempt = CoreClient.card_payments.void_card_authorization(
        V1::VoidCardAuthorizationRequest.new(idempotency:, order_id: order.id), deadline: CoreClient.deadline
      ).attempt
      PaymentWorkflows.signal(attempt, :cancel, { "reason" => "requested_by_customer" })
      render_resource(CardPaymentPresenter.call(attempt))
    end

    def card_payment
      order = own_order!(params[:id])
      attempt = CoreClient.card_payments.get_card_payment(V1::GetCardPaymentRequest.new(order_id: order.id),
                                                          deadline: CoreClient.deadline).attempt
      render_resource(CardPaymentPresenter.call(attempt))
    end

    # What the order brought in, with what it takes to check it without us.
    def receipt
      request = V1::GetReceiptRequest.new(order_id: own_order!(params[:id]).id, merchant_id:)
      found = CoreClient.ledger_log.get_receipt(request, deadline: CoreClient.deadline).receipt.presence
      render_resource({ "object" => "receipt", "order" => params[:id], "sealed" => !found.nil?,
                        "proof" => found && JSON.parse(found) })
    end

    private

    def buyer_facing_params
      { merchant_reference: params[:merchant_reference].to_s, return_url: params[:return_url].to_s }
    end

    def signal_attempt(attempt_id, name, payload)
      attempt = CoreClient.card_payments.get_card_payment(V1::GetCardPaymentRequest.new(attempt_id:),
                                                          deadline: CoreClient.deadline).attempt
      PaymentWorkflows.signal(attempt, name, payload)
      attempt
    end

    def intent_param
      INTENTS.fetch(params.fetch(:intent, "capture").to_s) do
        raise api_error(400, "invalid_request_error", "parameter_invalid", "intent must be capture or authorize", param: "intent")
      end
    end
  end
end
