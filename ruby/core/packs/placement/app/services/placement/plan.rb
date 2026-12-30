# frozen_string_literal: true

module Placement
  # What was asked for: which shops are looked after, and where each should
  # live. Kept in the database, so bin/mover goes on after a restart.
  class Plan
    SHOPS = Sequel[:placement][:shops]

    # Every shop with a row in SHOPS, and how it stands.
    def self.all(home)
      home[SHOPS].order(:created_at).all.map do |row|
        id = row[:merchant_id]
        { merchant_id: id, wanted: row[:wanted], cluster: row[:cluster], lives_on: Gate.new(home, id).live&.name }
      end
    end

    def initialize(home, merchant_id)
      @home = home
      @merchant_id = merchant_id
    end

    def move(to)
      Merchants.find!(@home, @merchant_id)
      target = Clusters.named(@home, to)
      row = @home[SHOPS].where(merchant_id: @merchant_id).first
      raise InvalidRequest, "the shop is not away" if target.home? && row.nil?
      return @home[SHOPS].where(merchant_id: @merchant_id).update(wanted: Clusters::HOME) if target.home?
      raise InvalidRequest, "bring the shop home from #{row[:cluster]} first" if row && row[:cluster] != to

      reasons = blockers
      raise InvalidRequest, "this shop cannot move yet: it has #{reasons.join(', ')}" if reasons.any?

      @home[SHOPS].insert_conflict(target: :merchant_id, update: { wanted: to })
                  .insert(merchant_id: @merchant_id, cluster: to, wanted: to)
    end

    # What the shop uses that only works at home, as names a person can act on.
    def blockers
      used = Catalog::BLOCKING.filter_map do |name, condition|
        where = ["merchant_id = '#{@merchant_id}'", condition].compact.join(" AND ")
        name.split(".").last.tr("_", " ") if @home["SELECT 1 FROM #{name} WHERE #{where} LIMIT 1"].any?
      end
      used << "sales by card or with prepaid money" if other_payments?
      used
    end

    private

    # Card payments follow Stripe, whose events arrive at home.
    def other_payments?
      orders = @home[Orders::TABLE].where(merchant_id: @merchant_id)
      return true if orders.where(status: "APPROVED").any?

      sql = <<~SQL
        SELECT 1 FROM orders.orders AS o INNER LOOKUP JOIN payments.payments AS p ON p.order_id = o.id
         WHERE o.merchant_id = ? AND p.method <> 'WALLET' LIMIT 1
      SQL
      @home[sql, @merchant_id].any?
    end
  end
end
