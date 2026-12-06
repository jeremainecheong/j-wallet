# frozen_string_literal: true

require "securerandom"

module Wallet
  # A P2P transfer: one journal moving money between two wallets' ledger
  # accounts, recorded once per idempotency key, in one transaction that also
  # writes the transfer row and its outbox event.
  class Transfer
    OPERATION = "wallet.transfer"

    def initialize(db)
      @db = db
    end

    def call(actor:, key:, from_wallet_id:, to_wallet_id:, amount:)
      validate!(from_wallet_id, to_wallet_id, amount)
      params = { from_wallet_id:, to_wallet_id:, amount_minor: amount.amount_minor, currency: amount.currency }

      Jwallet::Shared::Db.transaction(@db) do
        Idempotency.run(@db, actor:, operation: OPERATION, key:, params:) do
          move(Wallet.find!(@db, from_wallet_id), Wallet.find!(@db, to_wallet_id), amount)
        end
      end
    end

    private

    def validate!(from_wallet_id, to_wallet_id, amount)
      raise InvalidRequest, "amount must be positive" unless amount.positive?
      raise InvalidRequest, "cannot transfer to the same wallet" if from_wallet_id == to_wallet_id
    end

    def move(from, to, amount)
      [from, to].each do |wallet|
        raise InvalidRequest, "wallet #{wallet[:id]} is #{wallet[:status]}" unless wallet[:status] == "ACTIVE"
        unless wallet[:currency] == amount.currency
          raise InvalidRequest,
                "wallet #{wallet[:id]} holds #{wallet[:currency]}, not #{amount.currency}"
        end
      end

      transfer_id = SecureRandom.uuid
      entries = [[from[:ledger_account_id], -amount.amount_minor], [to[:ledger_account_id], amount.amount_minor]]
      journal_id = Ledger.post(@db, kind: "p2p_transfer", reference_type: OPERATION, reference_id: transfer_id,
                                    currency: amount.currency, entries:)
      @db[TRANSFERS].insert(id: transfer_id, from_wallet_id: from[:id], to_wallet_id: to[:id],
                            amount: amount.amount_minor, currency: amount.currency, journal_id:)
      Jwallet::Shared::Outbox.append(@db, topic: EVENTS_TOPIC, partition_key: from[:id], event_type: "wallet.transfer.completed",
                                          payload: { transfer_id:, journal_id:, from_wallet_id: from[:id], to_wallet_id: to[:id],
                                                     amount_minor: amount.amount_minor, currency: amount.currency })
      { "transfer_id" => transfer_id, "journal_id" => journal_id }
    end
  end
end
