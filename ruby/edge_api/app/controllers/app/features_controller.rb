# frozen_string_literal: true

module App
  # GET /app/organisations/:organisation_id/features: what jwallet has switched
  # off for the shop now, so that its dashboard can say so.
  class FeaturesController < BaseController
    def show
      request = V1::GetMissingFeaturesRequest.new(merchant_id: merchant_of(require_membership!))
      render json: { missing: CoreClient.features.get_missing_features(request, deadline:).keys.to_a }
    end
  end
end
