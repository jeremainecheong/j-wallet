# frozen_string_literal: true

require "securerandom"

module Wallet
  # A P2P transfer: one journal moving money between two wallets' ledger
  # accounts, recorded once per idempotency key, in one transaction that also
  # writes the transfer row and its outbox event. The sender's and the
  # recipient's KYC limits are checked in the same transaction.
  class Transfer
    OPERATION = "wallet.transfer"
    # Final for the key: a sender told no must not find the money gone later.
    REFUSALS = { Ledger::InsufficientFunds => %i[ledger_account_id], Identity::LimitExceeded => %i[code message],
                 **Risk::REFUSALS }.freeze

    def initialize(db)
      @db = db
    end

    def call(actor:, key:, from_wallet_id:, to_wallet_id:, amount:)
      validate!(from_wallet_id, to_wallet_id, amount)
      params = { from_wallet_id:, to_wallet_id:, amount_minor: amount.amount_minor, currency: amount.currency }

      risk = Risk.check(operation: "transfer", actor:, key:, amount:, from_wallet_id:, to_wallet_id:)
      result = Idempotency.settle(@db, actor:, operation: OPERATION, key:, params:, refusals: REFUSALS) do
        within(from_wallet_id:, to_wallet_id:, amount:) { risk.enforce!(@db) }
      end
      risk.record(result["transfer_id"])
      result
    end

    # The transfer itself, inside a transaction the caller already opened and
    # made idempotent.
    def within(from_wallet_id:, to_wallet_id:, amount:)
      validate!(from_wallet_id, to_wallet_id, amount)
      from, to = Wallet.lock_for_movement!(@db, [from_wallet_id, to_wallet_id], amount.currency)
      Limits.check_transfer!(@db, from, to, amount)
      yield if block_given?
      move(from, to, amount)
    end

    private

    def validate!(from_wallet_id, to_wallet_id, amount)
      raise InvalidRequest, "amount must be positive" unless amount.positive?
      raise InvalidRequest, "cannot transfer to the same wallet" if from_wallet_id == to_wallet_id
    end

    def move(from, to, amount)
      transfer_id = Jwallet::Shared::Ids.fresh
      entries = [[from[:ledger_account_id], -amount.amount_minor], [to[:ledger_account_id], amount.amount_minor]]
      # The transfer row and its event go in the journal's own statement.
      journal_id = Ledger.post(@db, kind: "p2p_transfer", reference_type: OPERATION, reference_id: transfer_id,
                                    currency: amount.currency, entries:) do |id|
        [@db[TRANSFERS].insert_sql(id: transfer_id, from_wallet_id: from[:id], to_wallet_id: to[:id],
                                   amount: amount.amount_minor, currency: amount.currency, journal_id: id),
         Jwallet::Shared::Outbox.insert_sql(@db, topic: EVENTS_TOPIC, partition_key: from[:id],
                                                 event_type: "wallet.transfer.completed",
                                                 payload: { transfer_id:, journal_id: id, from_wallet_id: from[:id],
                                                            to_wallet_id: to[:id], amount_minor: amount.amount_minor,
                                                            currency: amount.currency })]
      end
      { "transfer_id" => transfer_id, "journal_id" => journal_id }
    end
  end
end
