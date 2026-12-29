# frozen_string_literal: true

require "json"

module Accounts
  # The locations a member is kept to: an array of ids, or nil for everywhere.
  # An empty array is nowhere, never everywhere.
  module Reach
    module_function

    # What to keep for a role. Locations have to be open ones of this organisation.
    def check!(db, organisation_id, role, location_ids)
      return if location_ids.nil? || !Roles::AT_LOCATIONS.include?(role)

      ids = location_ids.uniq.sort
      raise InvalidRequest, "choose at least one location" if ids.empty?

      closed = ids - names(db, organisation_id, ids).keys
      raise InvalidRequest, "one of these locations has closed; choose again" if closed.any?

      ids
    end

    # Id => name of the organisation's open locations among these.
    def names(db, organisation_id, ids)
      return {} unless ids&.all? { Jwallet::Shared::Ids.uuid?(it) }

      merchants = db[Merchants::TABLE].where(organisation_id:).select_map(:id)
      merchants.flat_map { Locations.list(db, merchant_id: it) }.to_h { [it[:id], it[:name]] }.slice(*ids)
    end

    def dump(ids) = ids && Sequel.cast(JSON.generate(ids), :jsonb)
    def load(column) = column && JSON.parse(column.to_s)
  end
end
