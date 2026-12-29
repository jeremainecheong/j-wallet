# frozen_string_literal: true

module Till
  # The till screen's own endpoints, for a team member's session. Not part of
  # the public API: an API key is refused.
  class BaseController < ::V1::BaseController
    self.read_permissions = %w[till.sell business.view]

    # Which till the device is, and what it got for its user's PIN.
    REGISTER_HEADER = "JWallet-Till"
    STAFF_HEADER = "JWallet-Staff"

    before_action :session_only!
    after_action { response.headers["Cache-Control"] = "no-store" }

    private

    def session_only!
      return if @team_session

      raise api_error(401, "authentication_error", "session_missing", "Sign in to continue.")
    end

    def place
      @place ||= V1::TillPlace.new(register_id: request.headers[REGISTER_HEADER].to_s,
                                   staff_token: request.headers[STAFF_HEADER].to_s)
    end

    def till = CoreClient.till
    def deadline = CoreClient.deadline
  end
end
