# frozen_string_literal: true

require "securerandom"

module Risk
  # Who and what is always stopped or always let through. Writing it down who
  # did so is the caller's part (RiskDesk).
  module Entries
    TABLE = Sequel[:risk][:entries]
    KINDS = %w[buyer merchant card address device].freeze
    TREATMENTS = %w[BLOCK TRUST].freeze
    # What each kind is called for a person.
    WORDS = { "buyer" => "customer", "merchant" => "shop", "card" => "card", "address" => "network",
              "device" => "browser" }.freeze

    module_function

    # Takes the place of an earlier entry for the same thing. Returns its id.
    def add(db, kind:, value:, treatment:, by:, note: "")
      Jwallet::Shared::Db.require_transaction!(db)
      raise ArgumentError, "unknown kind #{kind}" unless KINDS.include?(kind)
      raise ArgumentError, "unknown treatment #{treatment}" unless TREATMENTS.include?(treatment)

      earlier = db[TABLE].where(kind:, value:, merchant_id: nil, removed_at: nil).for_update.all
      same = earlier.find { it[:treatment] == treatment }
      return same[:id] if same

      earlier.each { remove(db, it[:id], by:) }
      SecureRandom.uuid.tap { |id| db[TABLE].insert(id:, kind:, value:, treatment:, note:, created_by: by) }
    end

    # Returns the entry, or nil when there is no such one any more.
    def remove(db, id, by:)
      db[TABLE].where(id:, removed_at: nil).returning.update(removed_by: by, removed_at: Sequel.function(:now)).first
    end
  end
end
