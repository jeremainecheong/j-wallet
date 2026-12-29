# frozen_string_literal: true

module App
  # /app/organisations/:organisation_id/api_keys. merchant_id picks the
  # organisation's test or live merchant. A secret appears only in the
  # response that creates it.
  class ApiKeysController < BaseController
    def index
      keys = accounts.list_team_api_keys(scope, deadline:).api_keys
      render json: list(keys.map { TeamPresenter.api_key(it) })
    end

    def create
      created = accounts.create_team_api_key(V1::CreateTeamApiKeyRequest.new(scope:, name: string_param(:name)), deadline:)
      render json: { id: created.api_key_id, secret: created.secret }, status: :created
    end

    # grace_seconds: how long the old key keeps working.
    def roll
      grace_seconds = Integer(params[:grace_seconds].to_s, 10, exception: false)
      unless grace_seconds&.between?(0, 30.days.to_i)
        raise api_error(400, "invalid_request_error", "parameter_invalid", "grace_seconds must be a number of seconds",
                        param: "grace_seconds")
      end

      request = V1::RollTeamApiKeyRequest.new(scope:, api_key_id: params[:id].to_s, grace_seconds:)
      rolled = accounts.roll_team_api_key(request, deadline:)
      MerchantApiKeys.forget(rolled.old_secret_sha256)
      render json: { id: rolled.api_key_id, secret: rolled.secret }, status: :created
    end

    def destroy
      revoked = accounts.revoke_team_api_key(V1::RevokeTeamApiKeyRequest.new(scope:, api_key_id: params[:id].to_s), deadline:)
      MerchantApiKeys.forget(revoked.secret_sha256)
      head :no_content
    end

    private

    def scope = V1::ApiKeyScope.new(actor:, merchant_id: string_param(:merchant_id))
  end
end
