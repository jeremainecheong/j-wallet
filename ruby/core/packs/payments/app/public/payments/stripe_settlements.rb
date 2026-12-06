# frozen_string_literal: true

require "securerandom"

module Payments
  # Moves card money from the platform's Stripe pending balance to available
  # once Stripe says it is available. Python recon mirrors Stripe balance
  # transactions into recon.stripe_balance_txns but never writes money
  # tables (ADR 0003), so core posts the journal from those rows here.
  #
  # Each Stripe balance transaction is posted at most once: its id is claimed
  # in payments.stripe_settlements in the same transaction as the journal.
  module StripeSettlements
    BALANCE_TXNS = Sequel[:recon][:stripe_balance_txns]
    TABLE = Sequel[:payments][:stripe_settlements]
    CHARGE_TYPES = %w[charge payment].freeze

    module_function

    # Posts up to limit available charges not yet settled. Safe to run from
    # several processes at once. Returns the number posted.
    def post_available(db, limit: 100)
      pending(db, limit).count { |txn| post(db, txn) }
    end

    def pending(db, limit)
      # available_on, not the mirrored status: Stripe fixes it when the
      # transaction is created, while the mirror may lag behind.
      db[BALANCE_TXNS].where(type: CHARGE_TYPES, stripe_account: "platform")
                      .where { available_on <= Sequel::CURRENT_TIMESTAMP }
                      .exclude(stripe_txn_id: db[TABLE].select(:stripe_txn_id))
                      .order(:available_on, :stripe_txn_id).limit(limit).all
    end

    # Gross arrives as pending; when available, the platform holds the net
    # (amount - fee) and has paid Stripe's fee:
    #   stripe_pending +amount, stripe_available -(amount - fee), stripe_fees -fee
    # (platform asset and expense accounts carry negative balances).
    def post(db, txn)
      Jwallet::Shared::Db.transaction(db) do
        id = SecureRandom.uuid
        currency = txn[:currency].to_s.upcase
        claimed = db[TABLE].insert_conflict(target: :stripe_txn_id).returning(:id)
                           .insert(id:, stripe_txn_id: txn[:stripe_txn_id], amount: txn[:amount], fee: txn[:fee],
                                   net: txn[:amount] - txn[:fee], currency:, journal_id: nil)
        raise Sequel::Rollback if claimed.empty?

        journal_id = Ledger.post(db, kind: "stripe_settlement", reference_type: "payments.stripe_settlement",
                                     reference_id: id, currency:, entries: entries(db, txn, currency))
        db[TABLE].where(id:).update(journal_id:)
        true
      end || false
    end

    def entries(db, txn, currency)
      [
        [Ledger.platform_account(db, "stripe_pending", currency), txn[:amount]],
        [Ledger.platform_account(db, "stripe_available", currency), txn[:fee] - txn[:amount]],
        [Ledger.platform_account(db, "stripe_fees", currency), -txn[:fee]]
      ].reject { |_, value| value.zero? }
    end
    private_class_method :pending, :entries
  end
end
