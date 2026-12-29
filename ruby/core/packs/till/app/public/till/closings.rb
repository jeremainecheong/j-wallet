# frozen_string_literal: true

module Till
  # The end of a day at a till: every paid sale and every refund since the
  # last one, added up and fixed. A sale goes into the closing that finds it
  # paid, so one that is being paid right now goes into the next.
  module Closings
    TABLE = Sequel[:orders][:till_closings]
    REFUNDS = Sequel[:orders][:till_closing_refunds]
    LOOK_BACK = 35 * 86_400
    COLUMNS = %i[register_id location_id opened_at sales taken discounts tips rewards fees from_balance from_card from_prepaid
                 refunds refunded].freeze

    module_function

    # The same facts as a closing, for what is not closed yet.
    def so_far(db, merchant_id:, **at)
      register, = Place.staffed!(db, merchant_id:, **at)
      add_up(db, merchant_id, register)
    end

    # Ends the day at a till, once per id (a UUID the caller makes up).
    def create(db, id:, merchant_id:, closed_by: nil, at: {})
      raise InvalidRequest, "id must be a UUID" unless uuids?(id)
      return find!(db, merchant_id:, id:, within: at[:within]) if db[TABLE].where(id:, merchant_id:).any?

      register, person = Place.staffed!(db, merchant_id:, **at)
      now = add_up(db, merchant_id, register)
      if (now[:sales] + now[:refunds]).zero?
        raise SaleClosed.new("Nothing was sold or refunded since the last time.",
                             code: "till_empty")
      end

      save(db, now, id:, merchant_id:, staff_id: person&.fetch(:id), closed_by:)
      find!(db, merchant_id:, id:)
    end

    # Newest first, without :taxes and :people. Returns [rows, has_more].
    def list(db, merchant_id:, limit: 20, starting_after: nil, within: nil, **place)
      limit = 20 if limit.to_i.zero?
      raise InvalidRequest, "limit must be between 1 and 100" unless limit.between?(1, 100)

      scope = named(db).where(Sequel[:c][:merchant_id] => Merchants.find!(db, merchant_id)[:id])
      scope = scope.where([*place, [:location_id, within]].select(&:last).map { |name, value| [Sequel[:c][name], value] })
      unless starting_after.to_s.empty?
        cursor = row!(db, merchant_id, starting_after)
        scope = scope.where(Sequel.lit("(c.closed_at, c.id) < (?, ?)", cursor[:closed_at], cursor[:id]))
      end
      rows = scope.reverse(Sequel[:c][:closed_at], Sequel[:c][:id]).limit(limit + 1).all
      [rows.first(limit), rows.length > limit]
    end

    def find!(db, merchant_id:, id:, within: nil)
      row = row!(db, merchant_id, id)
      raise NotFound, "closing not found" if within && !within.include?(row[:location_id])

      row.merge(details(Totals.read(db, sold(db, merchant_id).where(Sequel[:s][:closing_id] => row[:id]))))
    end

    def add_up(db, merchant_id, register)
      since = Time.now - LOOK_BACK
      sales = Totals.read(db, not_closed(db, merchant_id, register, since))
      refunds = refunds(db, merchant_id, register, since)
      last = db[TABLE].where(till_id: register ? register[:id] : merchant_id).reverse(:number).first
      {
        register_id: register&.fetch(:id), register_name: register&.fetch(:name), location_id: register&.fetch(:location_id),
        location_name: register&.fetch(:location_name), opened_at: last ? last[:closed_at] : first_moment(sales, refunds),
        **Totals.of(db, sales), refunds: refunds.size, refunded: refunds.sum { it[:amount] }, **details(sales),
        sale_ids: sales.map { it[:id] }, refund_ids: refunds.map { it[:id] }
      }
    end

    def details(sales) = { people: Totals.people(sales), taxes: Totals.taxes(sales) }
    def first_moment(sales, refunds) = [*sales.map { it[:completed_at] }, *refunds.map { it[:created_at] }].min

    def sold(db, merchant_id)
      db[SALES.as(:s)].join(Orders::TABLE.as(:o), id: Sequel[:s][:order_id])
                      .where(Sequel[:s][:merchant_id] => merchant_id, Sequel[:o][:status] => "COMPLETED")
    end

    def not_closed(db, merchant_id, register, since)
      sold(db, merchant_id).where(Sequel[:s][:register_id] => register&.fetch(:id), Sequel[:s][:closing_id] => nil)
                           .where { s[:created_at] >= since }
    end

    # Refunds that went through and are in no closing, whenever the sale was. A reward that was given back is not money.
    def refunds(db, merchant_id, register, since)
      not_counted(db).where(Sequel[:s][:merchant_id] => merchant_id, Sequel[:s][:register_id] => register&.fetch(:id))
                     .where { (r[:status] =~ "SUCCEEDED") & (r[:created_at] >= since) }
                     .select { [r[:id], r[:created_at], (r[:amount] - r[:reward_amount]).as(:amount)] }.all
    end

    def not_counted(db)
      db[Refunds::TABLE.as(:r)].join(SALES.as(:s), order_id: Sequel[:r][:order_id])
                               .left_join(REFUNDS.as(:done), refund_id: Sequel[:r][:id]).where(Sequel[:done][:refund_id] => nil)
    end

    # Takes exactly the sales and refunds that were added up. When another closing got to one of them first, nothing is saved.
    def save(db, now, id:, merchant_id:, **by)
      till_id = now[:register_id] || merchant_id
      Jwallet::Shared::Db.transaction(db) do
        number = db[TABLE].where(till_id:).max(:number).to_i + 1
        db[TABLE].insert(id:, merchant_id:, till_id:, number:, **by, **now.slice(*COLUMNS))
        taken = db[SALES].where(id: now[:sale_ids], closing_id: nil).update(closing_id: id)
        raise already_closed unless taken == now[:sales]

        db[REFUNDS].multi_insert(now[:refund_ids].map { { refund_id: it, closing_id: id } })
      end
    rescue Sequel::UniqueConstraintViolation
      raise already_closed
    end

    def already_closed = SaleClosed.new("This till was just closed.", code: "till_just_closed")

    def named(db)
      db[TABLE.as(:c)].left_join(Registers::TABLE.as(:r), id: Sequel[:c][:register_id])
                      .left_join(Locations::TABLE.as(:l), id: Sequel[:c][:location_id])
                      .select(Sequel[:c].*, Sequel[:r][:name].as(:register_name), Sequel[:l][:name].as(:location_name))
    end

    def row!(db, merchant_id, id)
      row = named(db).where(Sequel[:c][:id] => id, Sequel[:c][:merchant_id] => merchant_id).first if uuids?(id, merchant_id)
      row or raise NotFound, "closing not found"
    end

    def uuids?(*ids) = ids.all? { Jwallet::Shared::Ids.uuid?(it) }
    private_class_method :add_up, :details, :first_moment, :sold, :not_closed, :refunds,
                         :not_counted, :save, :already_closed, :named, :row!,
                         :uuids?
  end
end
