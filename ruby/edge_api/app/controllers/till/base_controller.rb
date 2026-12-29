# frozen_string_literal: true

module Till
  # The till screen's own endpoints, for a team member's session. Not part of
  # the public API: an API key is refused.
  class BaseController < ::V1::BaseController
    include SessionOnly

    self.read_permissions = %w[till.sell business.view]

    # Which till the device is, and what it got for its user's PIN.
    REGISTER_HEADER = "JWallet-Till"
    STAFF_HEADER = "JWallet-Staff"

    private

    def place
      @place ||= V1::TillPlace.new(register_id: request.headers[REGISTER_HEADER].to_s,
                                   staff_token: request.headers[STAFF_HEADER].to_s, within:)
    end

    # Where the team member may be. On every call that reads or changes what
    # belongs to a location.
    def within = @team_session.within
    def till = CoreClient.till
    def deadline = CoreClient.deadline
  end
end
