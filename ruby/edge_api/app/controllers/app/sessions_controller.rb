# frozen_string_literal: true

module App
  # GET /app/sessions, DELETE /app/sessions/:id ("all" for every device),
  # DELETE /app/session (the one in use).
  class SessionsController < BaseController
    def index
      sessions = accounts.list_sessions(V1::UserRef.new(user_id:), deadline:).sessions
      # The others are other visitors.
      sessions = sessions.select { it.id == team_session.id } if SharedDemo.on?
      render json: list(sessions.map { TeamPresenter.session(it, current: it.id == team_session.id) })
    end

    def destroy
      session_id = params[:id].nil? ? team_session.id : params[:id].to_s
      session_id = "" if session_id == "all"
      accounts.revoke_session(V1::RevokeSessionRequest.new(user_id:, session_id:), deadline:)
      head :no_content
    end
  end
end
