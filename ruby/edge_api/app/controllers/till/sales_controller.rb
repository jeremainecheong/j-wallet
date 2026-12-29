# frozen_string_literal: true

module Till
  # POST /till/sales            {lines: [{item, choices, quantity} or {name, price, quantity}], amount}
  # GET  /till/sales            paid sales, newest first
  # GET  /till/sales/:id        what the till asks until it is paid
  # POST /till/sales/:id/cancel
  # Refunds: Till::RefundsController.
  class SalesController < BaseController
    self.write_permission = "till.sell"

    MAX_LINES = 60
    MAX_CHOICES = 120

    def index
      page = paged { |cursor| till.list_till_sales(V1::ListTillSalesRequest.new(merchant_id:, within:, **cursor), deadline:) }
      render_list(till_sales_path, page.sales.map { TillPresenter.sale(it) }, has_more: page.has_more)
    end

    def show = render_sale(till.get_till_sale(V1::GetTillSaleRequest.new(merchant_id:, within:, id: params[:id].to_s), deadline:))

    def create
      request = V1::CreateTillSaleRequest.new(idempotency:, merchant_id:, user_id: @team_session.user_id, lines:, place:,
                                              subtotal_minor: integer_param(:amount))
      render_sale(till.create_till_sale(request, deadline:))
    end

    def cancel
      render_sale(till.cancel_till_sale(V1::CancelTillSaleRequest.new(merchant_id:, within:, id: params[:id].to_s), deadline:))
    end

    private

    def render_sale(sale) = render_resource(TillPresenter.sale(sale))

    # The team's history is for changes to the business; sales have their own list.
    def record_dashboard_action = nil

    def lines
      given = params[:lines]
      return given.map { line(it) } if given.is_a?(Array) && given.size <= MAX_LINES && given.all?(ActionController::Parameters)

      raise bad_lines
    end

    def line(given)
      quantity = number(given[:quantity])
      if given[:item].present?
        return V1::TillSaleLine.new(item_id: given[:item].to_s, choices: choices(given[:choices]),
                                    quantity:)
      end

      # Words a visitor to the shared demo types would greet the next one.
      V1::TillSaleLine.new(name: SharedDemo.on? ? "" : given[:name].to_s, price_minor: number(given[:price]), quantity:)
    end

    def choices(given)
      return [] if given.nil?
      return given if given.is_a?(Array) && given.size <= MAX_CHOICES && given.all?(String)

      raise bad_lines
    end

    # core checks the amounts; this only makes sure they are numbers it can be sent.
    def number(value)
      number = value.is_a?(Integer) ? value : Integer(value.to_s, 10, exception: false)
      number&.between?(0, 1_000_000) ? number : raise(bad_lines)
    end

    def bad_lines
      api_error(400, "invalid_request_error", "parameter_invalid", "lines is not a list of sale lines", param: "lines")
    end
  end
end
