# frozen_string_literal: true

module Mutations
  class TurnOnPush < PushMutation
    description "Get notifications on this device, or change what they show"

    argument :endpoint, String, required: true, description: "The browser's address for notifications"
    argument :p256dh, String, required: true
    argument :auth, String, required: true
    argument :show_details, Boolean, required: true, description: "Show amounts and names, also on a locked screen"

    private

    def change(**) = PushDevice.save(core, **)
  end
end
