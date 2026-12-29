# frozen_string_literal: true

require "securerandom"

module Funds
  # Places, releases and consumes holds and reserves. Every method runs inside
  # the caller's Db.transaction.
  #
  # Lock order (see Payments::WalletPayment): the hold row (exclusive) is
  # locked before any ledger balance, and the ledger locks balances in
  # ledger-account-id order.
  class Holds
    def initialize(db)
      @db = db
    end

    def place(merchant_id:, currency:, amount_minor:, reason:, kind:, reference_type:, reference_id:, release_after:,
              uncleared: false)
      Jwallet::Shared::Db.require_transaction!(@db)
      validate!(amount_minor:, reason:, kind:, reference_type:, reference_id:)
      existing = reference_id && @db[HOLDS].where(reference_type:, reference_id:, kind:).first
      return { "hold_id" => existing[:id], "journal_id" => existing[:place_journal_id] } if existing

      merchant_id = Funds.find_merchant!(@db, merchant_id)
      hold_id = SecureRandom.uuid
      from_available = uncleared ? 0 : Ledger.balance(@db, account(merchant_id, :available, currency)).clamp(0, amount_minor)
      journal_id = post(kind: "funds_hold", hold_id:, currency:, entries: [
                          [account(merchant_id, :available, currency), -from_available],
                          [account(merchant_id, :pending, currency), -(amount_minor - from_available)],
                          [account(merchant_id, target(kind), currency), amount_minor]
                        ])
      @db[HOLDS].insert(id: hold_id, merchant_id:, kind:, amount: amount_minor, currency:, reason:, reference_type:,
                        reference_id:, from_available:, from_pending: amount_minor - from_available, release_after:,
                        place_journal_id: journal_id)
      event(merchant_id, hold_id, "hold.placed", kind:, amount_minor:, currency:, reason:)
      { "hold_id" => hold_id, "journal_id" => journal_id }
    end

    # Returns the release journal id. With only_if_active, returns nil instead
    # of raising when the hold has already ended (for the scheduled job).
    def release(hold_id:, only_if_active: false)
      hold = lock!(hold_id)
      return nil if only_if_active && hold[:status] != "ACTIVE"
      return hold[:end_journal_id] if hold[:status] == "RELEASED"

      ensure_active!(hold)
      journal_id = post(kind: "funds_hold_release", hold_id:, currency: hold[:currency], entries: [
                          [account(hold[:merchant_id], target(hold[:kind]), hold[:currency]), -hold[:amount]],
                          [account(hold[:merchant_id], :available, hold[:currency]), hold[:from_available]],
                          [account(hold[:merchant_id], :pending, hold[:currency]), hold[:from_pending]]
                        ])
      finish(hold, "RELEASED", journal_id, "hold.released")
    end

    def consume(hold_id:, to_ledger_account_id:, kind:)
      raise InvalidRequest, "journal kind is required" if kind.to_s.empty?

      hold = lock!(hold_id)
      return hold[:end_journal_id] if hold[:status] == "CONSUMED"

      ensure_active!(hold)
      journal_id = post(kind:, hold_id:, currency: hold[:currency], entries: [
                          [account(hold[:merchant_id], target(hold[:kind]), hold[:currency]), -hold[:amount]],
                          [to_ledger_account_id, hold[:amount]]
                        ])
      finish(hold, "CONSUMED", journal_id, "hold.consumed")
    end

    private

    def validate!(amount_minor:, reason:, kind:, reference_type:, reference_id:)
      raise InvalidRequest, "amount must be a positive Integer" unless amount_minor.is_a?(Integer) && amount_minor.positive?
      raise InvalidRequest, "reason is required" if reason.to_s.strip.empty?
      raise InvalidRequest, "kind must be one of #{KINDS.join(', ')}" unless KINDS.include?(kind)
      raise InvalidRequest, "reference_type and reference_id go together" if reference_type.nil? != reference_id.nil?
      raise InvalidRequest, "reference_id must be a UUID" if reference_id && !Jwallet::Shared::Ids.uuid?(reference_id)
    end

    def target(kind) = kind == "RESERVE" ? :reserve : :held

    def account(merchant_id, bucket, currency) = Funds.merchant_account(@db, merchant_id, bucket, currency)

    def lock!(hold_id)
      Jwallet::Shared::Db.require_transaction!(@db)
      raise NotFound, "hold #{hold_id} not found" unless Jwallet::Shared::Ids.uuid?(hold_id)

      @db[HOLDS].where(id: hold_id).for_update.first or raise NotFound, "hold #{hold_id} not found"
    end

    def ensure_active!(hold)
      raise InvalidState, "hold #{hold[:id]} is #{hold[:status]}" unless hold[:status] == "ACTIVE"
    end

    # Zero legs are left out: a ledger posting is never zero.
    def post(kind:, hold_id:, currency:, entries:)
      Ledger.post(@db, kind:, reference_type: "funds.hold", reference_id: hold_id, currency:,
                       entries: entries.reject { |_, amount| amount.zero? })
    end

    def finish(hold, status, journal_id, event_type)
      @db[HOLDS].where(id: hold[:id], status: "ACTIVE")
                .update(status:, end_journal_id: journal_id, ended_at: Sequel::CURRENT_TIMESTAMP)
      event(hold[:merchant_id], hold[:id], event_type, kind: hold[:kind], amount_minor: hold[:amount], currency: hold[:currency])
      journal_id
    end

    def event(merchant_id, hold_id, event_type, **details)
      Jwallet::Shared::Outbox.append(@db, topic: EVENTS_TOPIC, partition_key: hold_id, event_type:,
                                          payload: { hold_id:, merchant_id:, **details })
    end
  end
end
