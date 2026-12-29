# frozen_string_literal: true

module App
  # POST /app/sign_in (email), POST /app/sign_in/verify (sign_in_id, code).
  # Signing in and signing up are the same two steps: the first sign-in with
  # an address creates the user.
  class SignInsController < BaseController
    skip_before_action :authenticate_member!

    def create
      started = accounts.start_team_sign_in(V1::StartSignInRequest.new(email: string_param(:email)), deadline:)
      render json: { sign_in_id: started.sign_in_id, expires_at: started.expires_at_unix,
                     dev_code: SandboxDisplay.on? ? started.code : nil }
    end

    def verify
      request_proto = V1::VerifyTeamSignInRequest.new(
        sign_in_id: string_param(:sign_in_id), code: string_param(:code).gsub(/\s/, ""),
        user_agent: request.user_agent.to_s.scrub, ip: request.remote_ip.to_s
      )
      session = accounts.verify_team_sign_in(request_proto, deadline:)
      render json: { token: session.token, expires_at: session.expires_at_unix, created: session.created,
                     user: TeamPresenter.user(session.user) }
    end
  end
end
