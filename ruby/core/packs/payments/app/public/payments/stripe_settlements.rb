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
    # Everything core books against stripe_pending: money in, refunds out, and
    # refunds the buyer's bank sent back. Disputes and transfers are booked
    # against stripe_available straight away.
    TYPES = %w[charge payment refund payment_refund refund_failure payment_refund_failure].freeze

    module_function

    # Posts every available transaction not yet settled, batch by batch. Safe to
    # run from several processes at once. Returns the number posted.
    #
    # A transaction that cannot be posted is reported to on_error and skipped,
    # and the walk goes on after it, so one bad row never holds back the money
    # behind it. It is tried again on the next call.
    def post_available(db, limit: 100, on_error: method(:report))
      posted = 0
      after = nil
      loop do
        batch = pending(db, limit, after)
        posted += batch.count { |txn| post_or_skip(db, txn, on_error) }
        return posted if batch.size < limit

        after = batch.last
      end
    end

    def report(txn, error) = warn("settlement of #{txn[:stripe_txn_id]} failed: #{error.message}")

    def post_or_skip(db, txn, on_error)
      post(db, txn)
    rescue Sequel::DatabaseConnectionError, Sequel::DatabaseDisconnectError
      raise # not about this row
    rescue StandardError => e
      on_error.call(txn, e)
      false
    end

    def pending(db, limit, after)
      # available_on, not the mirrored status: Stripe fixes it when the
      # transaction is created, while the mirror may lag behind.
      scope = db[BALANCE_TXNS].where(type: TYPES, stripe_account: "platform")
                              .where { available_on <= Sequel::CURRENT_TIMESTAMP }
                              .exclude(stripe_txn_id: db[TABLE].select(:stripe_txn_id))
                              .exclude(bounced(db).exists)
      if after
        scope = scope.where(Sequel.lit("(available_on, stripe_txn_id) > (?, ?)", after[:available_on], after[:stripe_txn_id]))
      end
      scope.order(:available_on, :stripe_txn_id).limit(limit).all
    end

    # A bank payment gets its transaction when it is sent, and a second one
    # that undoes it if it bounces. Such a payment never became our money.
    def bounced(db)
      db[Sequel.as(BALANCE_TXNS, :back)].where(type: "payment_failure_refund", stripe_account: "platform")
                                        .where(Sequel[:back][:source_id] => Sequel[:recon][:stripe_balance_txns][:source_id])
                                        .select(1)
    end

    # Gross arrives as pending; when available, the platform holds the net
    # (amount - fee) and has paid Stripe's fee:
    #   stripe_pending +amount, stripe_available -(amount - fee), stripe_fees -fee
    # (platform asset and expense accounts carry negative balances). A refund
    # is the same with a negative amount.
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
    private_class_method :pending, :bounced, :report, :post_or_skip, :entries
  end
end
