# frozen_string_literal: true

module Types
  class PushPreferenceType < BaseObject
    description "One kind of notification"

    field :category, ID, null: false
    field :title, String, null: false
    field :description, String, null: false
    field :enabled, Boolean, null: false
  end

  class PushSettingsType < BaseObject
    description "Notifications on the device asking"

    field :public_key, String, null: false, description: "What the browser needs to say yes"
    field :on, Boolean, null: false, description: "Whether this device gets notifications"
    field :show_details, Boolean, null: false, description: "Whether they show amounts and names"
    field :preferences, [PushPreferenceType], null: false, description: "The kinds to choose from, for all the buyer's devices"
  end
end
