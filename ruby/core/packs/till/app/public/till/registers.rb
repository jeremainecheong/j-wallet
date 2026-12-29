# frozen_string_literal: true

require "securerandom"

module Till
  # The tills a shop sells on, each at one of its places. A shop without any
  # sells as it is; one with several has to say which.
  module Registers
    TABLE = Sequel[:orders][:till_registers]
    MAX = 500

    module_function

    # Open tills with the :location_name and :location_address they stand at, in the order places and tills were
    # added. A closed place closes its tills. within: only those at these locations.
    def list(db, merchant_id:, within: nil)
      place = { Sequel[:r][:merchant_id] => merchant_id, Sequel[:r][:location_id] => within }
      found = Jwallet::Shared::Ids.uuid?(merchant_id) ? standing(db).where(place.compact).all : []
      Merchants.find!(db, merchant_id) if found.empty? # every sale asks for this, so a shop with tills is not looked up twice
      found
    end

    # Which of these a device means by id. A shop with only one means that one.
    # nil: it has to be chosen, or the shop has none.
    def pick(registers, id)
      return registers.find { it[:id] == id } unless id.to_s.empty?

      registers.first if registers.one?
    end

    # Adds a till, or changes the one with this id. A shop with locations has to say which.
    def save(db, merchant_id:, name:, location_id: nil, id: nil)
      name = Catalog.name!(name)
      raise InvalidRequest, "name is required" if name.empty?

      # id keeps its value in here: the database may ask for all of this again, and no till was added then.
      saved = Jwallet::Shared::Db.transaction(db) do
        open = list(db, merchant_id:)
        place!(db, merchant_id, location_id)
        check_name!(open, name, location_id, id)
        id ? change(db, merchant_id, id, { name:, location_id: }) : add(db, open, { merchant_id:, name:, location_id: })
      end
      find!(db, merchant_id:, id: saved)
    end

    # Takes a till away. Its past sales keep pointing at it.
    def close(db, merchant_id:, id:)
      register = find!(db, merchant_id:, id:)
      change(db, merchant_id, id, { archived_at: Sequel::CURRENT_TIMESTAMP })
      register
    end

    # Where a till stands, closed or not, or nil.
    def location(db, id) = id && db[TABLE].where(id:).get(:location_id)

    def find!(db, merchant_id:, id:)
      known = [merchant_id, id].all? { Jwallet::Shared::Ids.uuid?(it) }
      row = standing(db).where(Sequel[:r][:id] => id, Sequel[:r][:merchant_id] => merchant_id).first if known
      row or raise NotFound, "till #{id} not found"
    end

    def standing(db)
      db[TABLE.as(:r)].left_join(Locations::TABLE.as(:l), id: Sequel[:r][:location_id])
                      .where(Sequel[:r][:archived_at] => nil, Sequel[:l][:archived_at] => nil)
                      .order(Sequel[:l][:created_at], Sequel[:r][:created_at], Sequel[:r][:id])
                      .select(Sequel[:r].*, Sequel[:l][:name].as(:location_name), Sequel[:l][:address].as(:location_address))
    end

    def place!(db, merchant_id, location_id)
      return Locations.find!(db, merchant_id:, id: location_id) if location_id
      return if Locations.list(db, merchant_id:).empty?

      raise InvalidRequest, "choose the location this till stands at"
    end

    def check_name!(open, name, location_id, id)
      taken = open.any? { it[:location_id] == location_id && it[:id] != id && it[:name].casecmp?(name) }
      raise InvalidRequest, "there is already a till called #{name} here" if taken
    end

    def add(db, open, values)
      raise InvalidRequest, "a shop can have at most #{MAX} tills" if open.size >= MAX

      db[TABLE].returning(:id).insert(id: SecureRandom.uuid, **values).first[:id]
    end

    def change(db, merchant_id, id, values)
      find!(db, merchant_id:, id:)
      db[TABLE].where(id:).update(values)
      id
    end
    private_class_method :standing, :place!, :check_name!, :add, :change
  end
end
