# frozen_string_literal: true

module Rewards
  # A shop's terms. Rows never change apart from ended_at, so they are kept in
  # memory by id: a payment then reads nothing more to know them.
  module Programs
    KINDS = %w[STAMPS CASHBACK].freeze
    TERMS = %i[kind currency every reward_amount percent_bps min_purchase expiry_months].freeze
    MAX_KEPT = 10_000
    @kept = {}
    @lock = Mutex.new

    module_function

    def active(db, merchant) = merchant[:rewards_program_id] && find(db, merchant[:rewards_program_id])

    def find(db, id)
      @lock.synchronize { @kept[id] } || begin
        row = db[PROGRAMS].where(id:).first or return
        keep(id => row).fetch(id)
      end
    end

    # {merchant id => its program or nil}, for many merchant rows in at most one read.
    def active_all(db, merchants)
      ids = merchants.to_h { it.values_at(:id, :rewards_program_id) }
      known = @lock.synchronize { @kept.slice(*ids.values) }
      unknown = ids.values.compact.uniq - known.keys
      known = known.merge(keep(Jwallet::Shared::Bulk.find(db, PROGRAMS, unknown))) if unknown.any?
      ids.transform_values { known[it] }
    end

    def set(db, merchant_id:, actor:, terms:)
      raise InvalidRequest, "actor is required" if actor.to_s.empty?

      terms = check!(terms)
      Merchants.find!(db, merchant_id)
      Jwallet::Shared::Db.transaction(db) do
        current = lock_active(db, merchant_id)
        next current if current&.slice(*TERMS) == terms

        close(db, current)
        row = db[PROGRAMS].returning.insert(merchant_id:, created_by: actor, **terms).first
        db[Merchants::TABLE].where(id: merchant_id).update(rewards_program_id: row[:id])
        row
      end
    end

    def finish(db, merchant_id:)
      Merchants.find!(db, merchant_id)
      Jwallet::Shared::Db.transaction(db) do
        close(db, lock_active(db, merchant_id))
        db[Merchants::TABLE].where(id: merchant_id).update(rewards_program_id: nil)
      end
      nil
    end

    def keep(rows)
      rows.each_value(&:freeze)
      @lock.synchronize do
        @kept.clear if @kept.size + rows.size > MAX_KEPT
        @kept.update(rows)
      end
      rows
    end

    # What a card of stamps costs: the visits before the free one.
    def stamps_needed(program) = program[:every] - 1

    # The merchant row's lock makes payments under way finish on the old terms.
    def lock_active(db, merchant_id)
      db[Merchants::TABLE].where(id: merchant_id).for_update.first
      db[PROGRAMS].where(merchant_id:, ended_at: nil).first
    end

    def close(db, program)
      db[PROGRAMS].where(id: program[:id]).update(ended_at: Sequel::CURRENT_TIMESTAMP) if program
    end

    def check!(terms)
      terms = TERMS.to_h { [it, terms[it]] }
      raise InvalidRequest, "kind must be one of #{KINDS.join(', ')}" unless KINDS.include?(terms[:kind])
      raise InvalidRequest, "currency must be a three-letter ISO code" unless terms[:currency].to_s.match?(/\A[A-Z]{3}\z/)

      within!(terms, :expiry_months, 1..24)
      within!(terms, :min_purchase, 0..100_000)
      terms[:kind] == "STAMPS" ? check_stamps!(terms) : check_cashback!(terms)
    end

    def check_stamps!(terms)
      within!(terms, :every, 3..20)
      within!(terms, :reward_amount, 1..50_000)
      if terms[:reward_amount] > terms[:min_purchase] * stamps_needed(terms)
        raise InvalidRequest, "the reward is worth more than what a customer has to spend to earn it; raise the smallest purchase"
      end

      terms.merge(percent_bps: nil)
    end

    def check_cashback!(terms)
      within!(terms, :percent_bps, 50..2000)
      terms.merge(every: nil, reward_amount: nil)
    end

    def within!(terms, name, range)
      return if terms[name].is_a?(Integer) && range.cover?(terms[name])

      raise InvalidRequest, "#{name} must be between #{range.min} and #{range.max}"
    end
    private_class_method :keep, :lock_active, :close, :check!, :check_stamps!, :check_cashback!, :within!
  end
end
