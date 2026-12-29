# frozen_string_literal: true

module V1
  # POST, GET /v1/subscription_plans, GET /v1/subscription_plans/:id,
  # POST /v1/subscription_plans/:id (name, description, status).
  #
  # core scopes every call to the authenticated merchant; another merchant's
  # plan is reported as missing.
  class SubscriptionPlansController < BaseController
    self.write_permission = "payments.manage"

    UNITS = %w[week month year].freeze
    STATUSES = %w[active closed ended].freeze

    def index
      page = paged { |cursor| service.list_subscription_plans(V1::ListSubscriptionPlansRequest.new(merchant_id:, **cursor), deadline:) }
      render_list(v1_subscription_plans_path, page.plans.map { SubscriptionPresenter.plan(it) }, has_more: page.has_more)
    end

    def show
      render_plan(service.get_subscription_plan(V1::GetSubscriptionPlanRequest.new(merchant_id:, id: params[:id].to_s),
                                                deadline:))
    end

    def create
      request = V1::CreateSubscriptionPlanRequest.new(
        idempotency:, merchant_id:, name: params[:name].to_s, description: params[:description].to_s,
        price: V1::Money.new(amount_minor: integer_param(:amount), currency: currency_param),
        period_unit: one_of(:period_unit, UNITS, default: "month"),
        period_count: small(:period_count, 1), trial_days: small(:trial_days, 0)
      )
      render_plan(service.create_subscription_plan(request, deadline:))
    end

    # Only what is sent changes. The price, period and trial never do.
    def update
      changes = %i[name description].select { params.key?(it) }.to_h { [it, params[it].to_s] }
      changes[:status] = one_of(:status, STATUSES) if params.key?(:status)
      request = V1::UpdateSubscriptionPlanRequest.new(merchant_id:, id: params[:id].to_s, **changes)
      render_plan(service.update_subscription_plan(request, deadline:))
    end

    private

    def service = CoreClient.subscriptions
    def deadline = CoreClient.deadline
    def render_plan(response) = render_resource(SubscriptionPresenter.plan(response.plan))

    def one_of(name, allowed, default: nil)
      value = params.fetch(name, default).to_s
      return value.upcase if allowed.include?(value)

      raise api_error(400, "invalid_request_error", "parameter_invalid", "#{name} must be one of #{allowed.join(', ')}",
                      param: name.to_s)
    end

    # Core says which numbers make sense; these travel as int32.
    def small(name, default)
      value = integer_param(name, required: false) || default
      return value if value.between?(-1_000_000, 1_000_000)

      raise api_error(400, "invalid_request_error", "parameter_invalid", "#{name} is out of range", param: name.to_s)
    end
  end
end
