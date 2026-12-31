# frozen_string_literal: true

module Placement
  # What was asked for: which shops are looked after, and where each should
  # live. Kept in the database, so bin/mover goes on after a restart.
  class Plan
    SHOPS = Sequel[:placement][:shops]

    class << self
      # Every shop with a row in SHOPS: [{merchant_id:, wanted:, cluster:, automatic:, reason:, decided_at:}]
      def wanted(home)
        home[SHOPS].order(:created_at).select(:merchant_id, :wanted, :cluster, :automatic, :reason, :decided_at).all
      end

      # The same, and how it stands. lives_on: nil while it moves, or while nobody can say.
      def all(home)
        wanted(home).map do |row|
          clusters = [Clusters.own(home), Clusters.named(home, row[:cluster])]
          { **row.slice(:merchant_id, :wanted, :cluster), lives_on: Gate.new(home, row[:merchant_id], clusters:).live&.name }
        rescue Reach::Unreachable
          { **row.slice(:merchant_id, :wanted, :cluster), lives_on: nil }
        end
      end
    end

    def initialize(home, merchant_id)
      @home = home
      @merchant_id = merchant_id
    end

    # why: the balancer's reason. Without one a person asked, and the balancer leaves the shop alone.
    def move(to, why: nil)
      note = { automatic: !why.nil?, reason: why, decided_at: Sequel::CURRENT_TIMESTAMP }
      Merchants.find!(@home, @merchant_id)
      target = Clusters.named(@home, to)
      row = @home[SHOPS].where(merchant_id: @merchant_id).first
      raise InvalidRequest, "the shop is not away" if target.home? && row.nil?
      return @home[SHOPS].where(merchant_id: @merchant_id).update(wanted: target.name, **note) if target.home?
      raise InvalidRequest, "bring the shop home from #{row[:cluster]} first" if row && row[:cluster] != to

      reasons = blockers
      raise InvalidRequest, "this shop cannot move yet: it has #{reasons.join(', ')}" if reasons.any?

      @home[SHOPS].insert_conflict(target: :merchant_id, update: { wanted: to, **note })
                  .insert(merchant_id: @merchant_id, cluster: to, wanted: to, **note)
    end

    # Stops looking after a shop that is home again. Its copy is not kept up to
    # date any more, so the next move starts with a new one.
    def forget
      cluster = @home[SHOPS].where(merchant_id: @merchant_id).get(:cluster) or return
      @home[SHOPS].where(merchant_id: @merchant_id).delete
      [@home, Clusters.named(@home, cluster).db].each { it[Copy::COPIES].where(merchant_id: @merchant_id).delete }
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
