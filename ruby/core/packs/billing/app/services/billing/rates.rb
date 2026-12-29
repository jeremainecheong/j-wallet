# frozen_string_literal: true

module Billing
  # Writes the rates payments are charged onto the merchant rows, with a
  # record of who changed them and why. A payment holds a shared lock on its
  # merchant, so each payment sees the old rates or the new ones, never a mix.
  class Rates
    FIELDS = %w[card_fee_bps card_fee_fixed wallet_fee_bps wallet_fee_fixed].freeze

    def initialize(db)
      @db = db
    end

    # Puts a plan's rates on every merchant of the account, unless the
    # customer has rates of their own. Runs in the caller's transaction.
    def apply_plan(account, plan, reason:, actor: "billing")
      return if account[:custom_rates]

      write(account[:id], Catalog.rates(plan), source: "PLAN", plan_id: plan["id"], reason:, actor:)
    end

    def customise(actor:, merchant_id:, rates:, reason:)
      rates = validate(rates)
      raise InvalidRequest, "reason is required" if reason.to_s.strip.empty?

      change(merchant_id) do |account|
        @db[ACCOUNTS].where(id: account[:id]).update(custom_rates: true)
        write(account[:id], rates, source: "CUSTOM", plan_id: nil, reason:, actor:)
      end
    end

    def clear(actor:, merchant_id:, reason:)
      change(merchant_id) do |account|
        @db[ACCOUNTS].where(id: account[:id]).update(custom_rates: false)
        apply_plan(account.merge(custom_rates: false), Catalog.find!(@db, account[:plan_id]), reason:, actor:)
      end
    end

    # The rates a merchant pays now, whatever set them.
    def self.of(merchant)
      { "card_fee_bps" => merchant[:fee_bps], "card_fee_fixed" => merchant[:fee_fixed],
        "wallet_fee_bps" => merchant[:wallet_fee_bps] || merchant[:fee_bps],
        "wallet_fee_fixed" => merchant[:wallet_fee_fixed] || merchant[:fee_fixed] }
    end

    private

    def change(merchant_id)
      account_id = Accounts.for_merchant(@db, merchant_id)[:id]
      Jwallet::Shared::Db.transaction(@db) { yield Accounts.lock!(@db, account_id) }
      Rates.of(Merchants.find!(@db, merchant_id))
    end

    def write(account_id, rates, source:, plan_id:, reason:, actor:)
      Accounts.merchant_ids(@db, account_id).each do |merchant_id|
        next if Rates.of(Merchants.find!(@db, merchant_id)) == rates

        @db[Merchants::TABLE].where(id: merchant_id).update(
          fee_bps: rates["card_fee_bps"], fee_fixed: rates["card_fee_fixed"],
          wallet_fee_bps: rates["wallet_fee_bps"], wallet_fee_fixed: rates["wallet_fee_fixed"]
        )
        @db[RATE_CHANGES].insert(merchant_id:, source:, plan_id:, **rates.transform_keys(&:to_sym), reason:, created_by: actor)
      end
    end

    def validate(rates)
      rates = rates.transform_keys(&:to_s).slice(*FIELDS)
      FIELDS.each do |field|
        range = field.end_with?("bps") ? (0..10_000) : (0..100_000)
        unless rates[field].is_a?(Integer) && range.cover?(rates[field])
          raise InvalidRequest,
                "#{field} must be between 0 and #{range.max}"
        end
      end
      rates
    end
  end
end
