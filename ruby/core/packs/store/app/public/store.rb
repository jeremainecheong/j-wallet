# frozen_string_literal: true

require "json"

# A shop's online store: what it says about itself, when it is open, and how
# many orders it can take. See Pickups for the orders.
module Store
  STORES = Sequel[:orders][:stores]
  # The longest a shop can pause for in one go; it opens again by itself.
  MAX_PAUSE = 24 * 60
  MAX_PREP = 240
  # What a customer is told while jwallet has stores switched off. Nobody knows for how long.
  SWITCHED_OFF_FOR = 3_600

  class NotFound < StandardError; end
  class InvalidRequest < StandardError; end

  # The store cannot take this order now. code says why, for edge_api.
  class Refused < StandardError
    attr_reader :code

    def initialize(message, code:)
      super(message)
      @code = code
    end
  end

  module_function

  # The shop's store with its name and time zone, or nil when it never set one up.
  def find(db, merchant_id:)
    raise NotFound, "store not found" unless Jwallet::Shared::Ids.uuid?(merchant_id)

    stores(db).where(Sequel[:s][:merchant_id] => merchant_id).first&.then { parse(it) }
  end

  # What a customer opens. A store that is not published is reported as missing,
  # and one of a shop without the feature as paused.
  def open!(db, slug:)
    row = stores(db).where(slug: slug.to_s.downcase, published: true).first or raise NotFound, "store #{slug} not found"
    store = parse(row)
    Features.use?("online_store", store[:merchant_id]) ? store : store.merge(paused_until: Time.now + SWITCHED_OFF_FOR)
  end

  # Creates the store or changes it. fields are the columns of orders.stores;
  # what is not given stays as it is. Returns the store.
  def save(db, merchant_id:, **fields)
    Jwallet::Shared::Db.transaction(db) do
      merchant = Merchants.find!(db, merchant_id)
      values = Settings.check!(db, merchant[:id], fields)
      now = find(db, merchant_id:)
      values[:slug] ||= Settings.free_slug(db, merchant[:name]) unless now
      write(db, merchant[:id], values, new: now.nil?)
      find(db, merchant_id:).tap { Settings.publishable!(db, it) if it[:published] }
    end
  rescue Sequel::UniqueConstraintViolation
    raise InvalidRequest, "another shop already has that address"
  end

  # No new orders for this many minutes; 0 opens it again.
  def pause(db, merchant_id:, minutes:)
    raise InvalidRequest, "minutes must be between 0 and #{MAX_PAUSE}" unless minutes.between?(0, MAX_PAUSE)

    change(db, merchant_id, paused_until: minutes.zero? ? nil : Sequel.lit("now() + ?::INTERVAL", "#{minutes} minutes"))
  end

  # How long an order takes right now. Orders already placed keep their promise.
  def prep(db, merchant_id:, minutes:)
    raise InvalidRequest, "minutes must be between 0 and #{MAX_PREP}" unless minutes.between?(0, MAX_PREP)

    change(db, merchant_id, prep_minutes: minutes)
  end

  # Where to pick up: what the store says, else its location's address.
  def address(db, store)
    return store[:address] unless store[:address].empty? && store[:location_id]

    db[Locations::TABLE].where(id: store[:location_id]).get(:address).to_s
  end

  def paused?(store, now = Time.now) = !store[:paused_until].nil? && store[:paused_until] > now

  def change(db, merchant_id, **values)
    changed = Jwallet::Shared::Ids.uuid?(merchant_id) && db[STORES].where(merchant_id:).update(**values)
    changed == 1 ? find(db, merchant_id:) : raise(NotFound, "this shop has no store yet")
  end

  def write(db, merchant_id, values, new:)
    return db[STORES].insert(merchant_id:, **values) if new

    db[STORES].where(merchant_id:).update(**values, updated_at: Sequel::CURRENT_TIMESTAMP)
  end

  def stores(db)
    db[STORES.as(:s)].join(Merchants::TABLE.as(:m), id: Sequel[:s][:merchant_id])
                     .select(Sequel[:s].*, Sequel[:m][:name].as(:name), Sequel[:m][:time_zone].as(:time_zone),
                             Sequel[:m][:tax_number])
  end

  def parse(row)
    hours, closed_dates = row.values_at(:hours, :closed_dates).map { it.is_a?(String) ? JSON.parse(it) : it }
    row.merge(hours: hours.to_h.transform_values(&:to_a), closed_dates: closed_dates.to_a)
  end
  private_class_method :change, :write, :stores, :parse
end
