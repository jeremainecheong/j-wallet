# frozen_string_literal: true

require "digest"

module Till
  # What each person sold, worked and got in tips over some days.
  module People
    NOBODY = { sales: 0, amount: 0, refunded: 0, tips: 0, tips_due: 0, seconds: 0, working: false }.freeze
    BATCH = 1_000

    module_function

    # One row for everyone who sold or worked, most sold first: who it is
    # (staff_id, or taken_by when nobody had typed a PIN), sales, what
    # customers paid (amount, tips included), what was refunded of it since,
    # tips left on their sales, tips_due to them once shared, and the seconds
    # they worked.
    def summary(db, merchant_id:, from:, to:, location_id: nil, within: nil)
      Merchants.find!(db, merchant_id)
      shifts = Staff::Shifts.list(db, merchant_id:, from:, to:, location_id:, within:)
      people = Hash.new { |all, who| all[who] = { **who, **NOBODY } }
      sales(db, merchant_id, [location_id, within].compact, from, to).each { add_sale(people, it, shifts) }
      shifts.each { add_shift(people[{ staff_id: it[:staff_id] }], it, from, to) }
      people.values.sort_by { [-it[:amount], -it[:seconds]] }
    end

    # Who gets a tip: { who => amount }. A shared tip goes in equal parts to
    # everyone clocked in where and when it was paid; cents that do not divide
    # go to people the sale's id picks, so that the parts always add up to the
    # tip and nobody is always first. With nobody clocked in, the seller keeps it.
    def split(sale, tip, shifts)
      present = sale[:share_tips] ? present(sale, shifts) : []
      return { seller(sale) => tip } if present.empty?

      each, left = tip.divmod(present.size)
      first = Digest::SHA256.digest(sale[:id]).unpack1("N")
      present.each_with_index.to_h { |id, i| [{ staff_id: id }, each + ((i - first) % present.size < left ? 1 : 0)] }
    end

    def present(sale, shifts)
      at = sale[:completed_at]
      here = shifts.select do |shift|
        shift[:location_id] == sale[:location_id] && shift[:started_at] <= at && (shift[:ended_at].nil? || shift[:ended_at] > at)
      end
      here.map { it[:staff_id] }.uniq.sort
    end

    def add_sale(people, sale, shifts)
      person = people[seller(sale)]
      tip = tip_left(sale)
      person[:sales] += 1
      person[:amount] += sale[:amount] - sale[:reward]
      person[:refunded] += sale[:refunded]
      person[:tips] += tip
      split(sale, tip, shifts).each { |who, amount| people[who][:tips_due] += amount }
    end

    def add_shift(person, shift, from, to)
      person[:seconds] += Staff::Shifts.seconds(shift, from, to)
      person[:working] = true if shift[:ended_at].nil?
    end

    # A refund takes back what was sold first; only what goes beyond that comes out of the tip.
    def tip_left(sale)
      sold = sale[:subtotal] - sale[:discount_amount]
      sale[:amount] - sold - [sale[:refunded] - sold, 0].max
    end

    def seller(sale) = sale[:staff_id] ? { staff_id: sale[:staff_id] } : { taken_by: sale[:taken_by] }

    # Paid sales with :location_id, :reward and :refunded. places: each a location or a list of them, all of which have to fit.
    def sales(db, merchant_id, places, from, to)
      rows = Day.paid_between(db, merchant_id, from, to).where(places.map { [Sequel[:o][:location_id], it] })
      rows.select(Sequel[:s][:id], :subtotal, :taken_by, :staff_id, :share_tips, :order_id, Sequel[:o][:amount], :discount_amount,
                  :completed_at, Sequel[:o][:location_id]).all.each_slice(BATCH).flat_map { with_refunds(db, it) }
    end

    def with_refunds(db, sales)
      ids = sales.map { it[:order_id] }
      refunded = Refunds.totals_by_order(db, ids)
      rewards = Rewards.by_order(db, ids)
      sales.map { it.merge(refunded: refunded.fetch(it[:order_id], 0), reward: rewards.dig(it[:order_id], :used).to_i) }
    end
    private_class_method :present, :add_sale, :add_shift, :tip_left, :seller, :sales, :with_refunds
  end
end
