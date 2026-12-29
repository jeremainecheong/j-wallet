# frozen_string_literal: true

module V1
  # GET /v1/subscriptions (?status=, ?plan=), GET /v1/subscriptions/:id,
  # GET /v1/subscriptions/:id/payments, and POST /:id/cancel, /pause, /resume.
  #
  # Subscriptions begin on the plan's own page, where the customer agrees to
  # the terms, so there is nothing here to create one with.
  class SubscriptionsController < BaseController
    self.write_permission = "payments.manage"

    STATUSES = %w[joining trialing active past_due paused canceled].freeze
    # Who may see which person subscribed, as on the customers page. An API key may.
    CONTACTS = "customers.manage"

    def index
      filter = { status: status_param, plan_id: params[:plan].to_s }
      page = paged do |cursor|
        service.list_subscriptions(V1::ListSubscriptionsRequest.new(merchant_id:, **filter, **cursor), deadline:)
      end
      render_list(v1_subscriptions_path, page.subscriptions.map { present(it) }, has_more: page.has_more)
    end

    def show = render_resource(present(found.subscription))

    def payments
      render_list(payments_v1_subscription_path(params[:id]), found.charges.map { SubscriptionPresenter.payment(it) })
    end

    def cancel = change(now? ? :SUBSCRIPTION_CHANGE_CANCEL_NOW : :SUBSCRIPTION_CHANGE_CANCEL)
    def resume = change(:SUBSCRIPTION_CHANGE_KEEP)

    def pause
      months = integer_param(:months, required: false) || 0
      unless months.between?(0, 3)
        raise api_error(400, "invalid_request_error", "parameter_invalid", "months must be between 0 and 3", param: "months")
      end

      change(:SUBSCRIPTION_CHANGE_PAUSE, months:)
    end

    private

    def service = CoreClient.subscriptions
    def deadline = CoreClient.deadline
    def found = service.get_subscription(V1::GetSubscriptionRequest.new(merchant_id:, id: params[:id].to_s), deadline:)

    def present(sub)
      SubscriptionPresenter.subscription(sub, contacts: @team_session.nil? || @team_session.allows?(CONTACTS))
    end

    def change(change, **)
      request = V1::ChangeSubscriptionRequest.new(merchant_id:, id: params[:id].to_s, change:, **)
      render_resource(present(service.change_subscription(request, deadline:).subscription))
    end

    def now?
      { "" => false, "false" => false, "true" => true }.fetch(params[:immediately].to_s) do
        raise api_error(400, "invalid_request_error", "parameter_invalid", "immediately must be true or false",
                        param: "immediately")
      end
    end

    def status_param
      status = params[:status].to_s
      return status.upcase if status.empty? || STATUSES.include?(status)

      raise api_error(400, "invalid_request_error", "parameter_invalid", "status must be one of #{STATUSES.join(', ')}",
                      param: "status")
    end
  end
end
