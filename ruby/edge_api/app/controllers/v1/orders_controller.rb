# frozen_string_literal: true

module V1
  # POST /v1/orders, GET /v1/orders, GET /v1/orders/:id, POST /v1/orders/:id/capture.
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

    # Card capture arrives with Stripe payments; core answers UNIMPLEMENTED
    # (HTTP 501) until then.
    def capture
      order = own_order!(params[:id])
      CoreClient.orders.capture_order(V1::CaptureOrderRequest.new(idempotency:, order_id: order.id),
                                      deadline: CoreClient.deadline)
      render_resource(OrderPresenter.call(own_order!(order.id)))
    end

    private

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
