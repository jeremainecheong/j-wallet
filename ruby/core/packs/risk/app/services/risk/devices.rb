# frozen_string_literal: true

module Risk
  # The browsers each buyer uses, known by the keyed hash of an id our web
  # server gives them.
  module Devices
    TABLE = Sequel[:risk][:devices]

    module_function

    # Notes a sign-in. True when the buyer has other browsers, but not this one.
    def seen(db, buyer_id, device_key)
      known = db[TABLE].where(buyer_id:).select_map(:device_key)
      note(db, buyer_id, device_key)
      known.any? && !known.include?(device_key)
    end

    def note(db, buyer_id, device_key)
      db[TABLE].insert_conflict(target: %i[buyer_id device_key], update: { last_seen_at: Sequel.function(:now) })
               .insert(buyer_id:, device_key:)
    end
  end
end
