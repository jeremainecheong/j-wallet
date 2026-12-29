# frozen_string_literal: true

# For merchant endpoints that are not part of the public API: our own pages
# call them with a team member's session, and an API key is refused.
module SessionOnly
  extend ActiveSupport::Concern

  included do
    before_action :session_only!
    after_action { response.headers["Cache-Control"] = "no-store" }
  end

  private

  def session_only!
    return if @team_session

    raise api_error(401, "authentication_error", "session_missing", "Sign in to continue.")
  end
end
