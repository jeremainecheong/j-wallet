# frozen_string_literal: true

module App
  # Notifications on the member's own device:
  #   POST   /app/push/status  how this browser stands (endpoint, if it has one)
  #   POST   /app/push         turn on or change (endpoint, p256dh, auth, show_details)
  #   PATCH  /app/push         one kind on or off, on all their devices (category, enabled, endpoint)
  #   DELETE /app/push         turn off here (endpoint)
  class PushesController < BaseController
    def status
      show PushDevice.settings(CoreClient, owner:, session_id: team_session.id, endpoint: string_param(:endpoint), deadline:)
    end

    def create
      device = { endpoint: string_param(:endpoint), p256dh: string_param(:p256dh), auth: string_param(:auth),
                 show_details: params[:show_details] == true }
      show PushDevice.save(CoreClient, owner:, session_id: team_session.id, deadline:, **device)
    end

    def update
      show PushDevice.set(CoreClient, owner:, category: string_param(:category), enabled: params[:enabled] == true,
                                      endpoint: string_param(:endpoint), deadline:)
    end

    def destroy
      PushDevice.remove(CoreClient, audience: "user", endpoint: string_param(:endpoint), deadline:)
      head :no_content
    end

    private

    def owner = "user:#{user_id}"

    # key is null where notifications are not offered.
    def show(settings)
      render json: { key: settings&.public_key, on: settings&.on || false, show_details: settings&.show_details || false,
                     preferences: settings.to_h.fetch(:preferences, []) }
    end
  end
end
