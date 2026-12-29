# frozen_string_literal: true

module App
  # GET /app/organisations/:organisation_id/subscriptions: how a shop's
  # subscriptions are doing. merchant_id picks which of the organisation's
  # merchants, as on the rewards page. Plans and subscribers are on /v1.
  class SubscriptionsController < BaseController
    before_action { @organisation = require_permission!("business.view") }

    def show
      request = V1::GetSubscriptionResultsRequest.new(merchant_id: merchant_of(@organisation))
      render json: SubscriptionPresenter.results(CoreClient.subscriptions.get_subscription_results(request, deadline:))
    end
  end
end
