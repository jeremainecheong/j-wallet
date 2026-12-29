# frozen_string_literal: true

require "yaml"

module Billing
  # The plan catalogue. config/plans.yml is what is on sale; billing.plans
  # keeps every version ever sold. Plans are handled as Hashes with string
  # keys. Published versions never change, so they are cached for good.
  module Catalog
    FILE = File.expand_path("../../../config/plans.yml", __dir__)

    @by_id = {}
    @current = nil
    @lock = Mutex.new

    module_function

    # Remembered once the transaction that may have published them commits: after
    # a rollback a new database would not have the plans this process believes in.
    def current(db)
      known = @lock.synchronize { @current } and return known

      plans = sync(db, load_file)
      db.in_transaction? ? db.after_commit(savepoint: true) { remember(plans) } : remember(plans)
      plans
    end

    def remember(plans) = @lock.synchronize { @current = plans }

    def free(db) = current(db).find { free?(it) }

    def on_sale!(db, code)
      current(db).find { it["code"] == code } or raise InvalidRequest, "unknown plan #{code}"
    end

    def find!(db, id)
      @lock.synchronize do
        @by_id[id] ||= to_h(db[PLANS].where(id:).first || raise(NotFound, "plan #{id} not found"))
      end
    end

    def by_version!(db, code, version)
      to_h(db[PLANS].where(code:, version:).first || raise(NotFound, "plan #{code} version #{version} not found"))
    end

    def free?(plan) = plan["monthly_price"].zero?

    def rates(plan) = plan.slice("card_fee_bps", "card_fee_fixed", "wallet_fee_bps", "wallet_fee_fixed")

    # Publishes versions the database has not seen and returns the plans on
    # sale. A version edited in place is refused: subscribers were promised
    # the old terms.
    def sync(db, plans)
      raise InvalidRequest, "exactly one plan must be free" unless plans.one? { it[:monthly_price].zero? }

      plans.map { publish(db, it) }.sort_by { it["position"] }
    end

    def publish(db, plan)
      limits = Sequel.cast(JSON.generate(plan[:limits]), :jsonb)
      db[PLANS].insert_conflict(target: %i[code version]).insert(**plan, limits:)
      stored = to_h(db[PLANS].where(code: plan[:code], version: plan[:version]).first)
      changed = plan.keys.map(&:to_s).reject { stored[it] == plan[it.to_sym] }
      return stored if changed.empty?

      raise InvalidRequest, "plan #{plan[:code]} version #{plan[:version]} was already published with different " \
                            "#{changed.join(', ')}; raise its version in plans.yml"
    end

    def load_file(path = FILE)
      config = YAML.safe_load_file(path)
      config.fetch("plans").each_with_index.map do |plan, position|
        { code: plan.fetch("code"), version: plan.fetch("version"), name: plan.fetch("name"),
          description: plan.fetch("description"), position:, currency: config.fetch("currency"),
          monthly_price: plan.fetch("monthly_price"),
          card_fee_bps: plan.dig("card", "bps"), card_fee_fixed: plan.dig("card", "fixed"),
          wallet_fee_bps: plan.dig("wallet", "bps"), wallet_fee_fixed: plan.dig("wallet", "fixed"),
          included_payments: plan["included_payments"], overage_price: plan.fetch("overage_price", 0),
          limits: plan.fetch("limits", {}) }
      end
    end

    def to_h(row)
      limits = row[:limits]
      limits = JSON.parse(limits) if limits.is_a?(String)
      row.except(:created_at).transform_keys(&:to_s).merge("limits" => limits.to_h)
    end
  end
end
