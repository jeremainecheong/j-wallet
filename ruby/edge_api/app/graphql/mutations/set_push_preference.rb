# frozen_string_literal: true

module Mutations
  class SetPushPreference < PushMutation
    description "Choose whether to be notified about one kind of thing, on every device"

    argument :category, ID, required: true
    argument :enabled, Boolean, required: true
    argument :endpoint, String, required: false, description: "This browser's address for notifications, if it has one"

    private

    def change(endpoint: nil, **) = PushDevice.set(core, endpoint:, **)
  end
end
