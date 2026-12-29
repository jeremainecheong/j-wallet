# frozen_string_literal: true

# Notifications on the device asking, from core: for buyers (GraphQL) and for
# shop teams (App::PushesController).
module PushDevice
  V1 = Jwallet::Core::V1

  module_function

  # nil in the shared demo: its people are everyone's, and a visitor would hear about all the others.
  def settings(core, owner:, endpoint:, deadline:, session_id: "")
    return if SharedDemo.on?

    core.push.get_push_settings(V1::GetPushSettingsRequest.new(owner:, endpoint: endpoint.to_s, session_id:), deadline:)
  end

  def save(core, owner:, deadline:, session_id: "", **device)
    core.push.save_push_device(V1::SavePushDeviceRequest.new(owner:, session_id:, **device), deadline:)
  end

  def set(core, owner:, category:, enabled:, endpoint:, deadline:)
    core.push.set_push_preference(V1::SetPushPreferenceRequest.new(owner:, category:, enabled:, endpoint: endpoint.to_s),
                                  deadline:)
  end

  def remove(core, audience:, endpoint:, deadline:)
    core.push.remove_push_device(V1::RemovePushDeviceRequest.new(audience:, endpoint:), deadline:)
  end

  # On the way out. A core that does not answer must not keep anyone signed in; the browser drops the address too.
  def forget(core, audience:, endpoint:, deadline:)
    remove(core, audience:, endpoint:, deadline:) if endpoint.present?
  rescue GRPC::BadStatus => e
    Rails.logger.warn("push device not removed: #{e.class}")
  end
end
