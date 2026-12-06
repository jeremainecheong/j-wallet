# frozen_string_literal: true

module V1
  # Orders and their card payments (confirm, capture, void, card_payment).
  class OrdersController < BaseController
    INTENTS = { "capture" => :ORDER_INTENT_CAPTURE, "authorize" => :ORDER_INTENT_AUTHORIZE }.freeze

    def index
      page = CoreClient.orders.list_orders(
        V1::ListOrdersRequest.new(merchant_id:, limit: integer_param(:limit, required: false) || 0,
                                  starting_after: params[:starting_after].to_s),
        deadline: CoreClient.deadline
      )
      render json: { object: "list", url: v1_orders_path, has_more: page.has_more,
                     data: page.orders.map { |order| versioned(OrderPresenter.call(order)) } }
    end

    def show
      render_resource(OrderPresenter.call(own_order!(params[:id])))
    end

    def create
      request = V1::CreateOrderRequest.new(
        idempotency:, merchant_id:, intent: intent_param,
        amount: V1::Money.new(amount_minor: integer_param(:amount), currency: currency_param),
        merchant_reference: params[:merchant_reference].to_s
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

    private

    def signal_attempt(attempt_id, name, payload)
      attempt = CoreClient.card_payments.get_card_payment(V1::GetCardPaymentRequest.new(attempt_id:),
                                                          deadline: CoreClient.deadline).attempt
      PaymentWorkflows.signal(attempt, name, payload)
      attempt
    end

    # Another merchant's order is reported as missing, not forbidden, so ids
    # cannot be probed.
    def own_order!(id)
      order = CoreClient.orders.get_order(V1::GetOrderRequest.new(id: id.to_s), deadline: CoreClient.deadline).order
      return order if order.merchant_id == merchant_id

      raise api_error(404, "invalid_request_error", "resource_missing", "order #{id} not found", param: "id")
    end

    def integer_param(name, required: true)
      value = params[name]
      return nil if value.blank? && !required

      integer = value.is_a?(Integer) ? value : Integer(value.to_s, 10, exception: false)
      return integer if integer

      raise api_error(400, "invalid_request_error", value.blank? ? "parameter_missing" : "parameter_invalid",
                      "#{name} must be an integer", param: name.to_s)
    end

    def currency_param
      currency = params[:currency].to_s
      return currency.upcase if currency.match?(/\A[a-zA-Z]{3}\z/)

      raise api_error(400, "invalid_request_error", currency.empty? ? "parameter_missing" : "parameter_invalid",
                      "currency must be a three-letter ISO code", param: "currency")
    end

    def intent_param
      INTENTS.fetch(params.fetch(:intent, "capture").to_s) do
        raise api_error(400, "invalid_request_error", "parameter_invalid", "intent must be capture or authorize", param: "intent")
      end
    end
  end
end
