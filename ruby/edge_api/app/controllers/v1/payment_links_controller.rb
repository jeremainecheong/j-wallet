# frozen_string_literal: true

module V1
  # POST /v1/payment_links, GET /v1/payment_links, GET /v1/payment_links/:id,
  # POST /v1/payment_links/:id (title, description, active, quantity).
  #
  # core scopes every call to the authenticated merchant; another merchant's
  # link is reported as missing. A link's orders: GET /v1/orders?payment_link=:id.
  class PaymentLinksController < BaseController
    self.write_permission = "payments.manage"

    PRICINGS = { "fixed" => :PAYMENT_LINK_PRICING_FIXED, "open" => :PAYMENT_LINK_PRICING_OPEN }.freeze

    def index
      page = paged { |cursor| links.list_payment_links(V1::ListPaymentLinksRequest.new(merchant_id:, **cursor), deadline:) }
      items = page.payment_links.map { |link| PaymentLinkPresenter.call(link) }
      render_list(v1_payment_links_path, items, has_more: page.has_more)
    end

    def show
      request = V1::GetPaymentLinkRequest.new(merchant_id:, id: params[:id].to_s)
      render_link(links.get_payment_link(request, deadline:))
    end

    def create
      # core's names end in _minor; the merchant's do not.
      amounts = %i[amount minimum suggested].to_h { [:"#{it}_minor", integer_param(it, required: false) || 0] }
      request = V1::CreatePaymentLinkRequest.new(
        idempotency:, merchant_id:, pricing: pricing_param, currency: currency_param,
        quantity: integer_param(:quantity, required: false), **amounts,
        **(SharedDemo.on? ? { title: SharedDemo::LINK_TITLE } : buyer_facing_params)
      )
      render_link(links.create_payment_link(request, deadline:))
    end

    # Only what is sent changes. An empty quantity removes the limit.
    def update
      changes = %i[title description].select { params.key?(it) }.to_h { [it, params[it].to_s] }
      changes[:active] = boolean_param(:active) if params.key?(:active)
      changes[:quantity] = integer_param(:quantity, required: false) || 0 if params.key?(:quantity)
      request = V1::UpdatePaymentLinkRequest.new(merchant_id:, id: params[:id].to_s, **changes)
      render_link(links.update_payment_link(request, deadline:))
    end

    private

    def links = CoreClient.payment_links
    def deadline = CoreClient.deadline
    def render_link(response) = render_resource(PaymentLinkPresenter.call(response.payment_link))

    def buyer_facing_params = %i[title description return_url].to_h { [it, params[it].to_s] }

    def pricing_param
      PRICINGS.fetch(params.fetch(:pricing, "fixed").to_s) do
        raise api_error(400, "invalid_request_error", "parameter_invalid", "pricing must be fixed or open", param: "pricing")
      end
    end

    def boolean_param(name)
      { "true" => true, "false" => false }.fetch(params[name].to_s) do
        raise api_error(400, "invalid_request_error", "parameter_invalid", "#{name} must be true or false", param: name.to_s)
      end
    end
  end
end
