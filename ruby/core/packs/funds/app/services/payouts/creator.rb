# frozen_string_literal: true

module Payouts
  # Creates a payout by schedule: everything the merchant may be paid now, in
  # one transaction.
  #
  # Lock order matches the rest of core: merchant (shared) -> ledger
  # balances (exclusive, by account id, inside Ledger.post). The claim reads
  # the postings and inserts payout_items in the same SERIALIZABLE
  # transaction, so a posting made concurrently either commits first and is
  # claimed, or makes this transaction retry. The same holds for a payout the
  # shop asks for at the same moment: one of them finds the money gone.
  class Creator
    OPERATION = "payouts.create"

    def initialize(db)
      @db = db
    end

    def call(actor:, key:, merchant_id:, currency:, minimum:)
      raise InvalidRequest, "minimum must be positive" unless minimum.is_a?(Integer) && minimum.positive?
      raise InvalidRequest, "merchant_id must be a UUID" unless Jwallet::Shared::Ids.uuid?(merchant_id)

      result = Jwallet::Shared::Db.transaction(@db) do
        Idempotency.run(@db, actor:, operation: OPERATION, key:, params: { merchant_id:, currency:, minimum: }) do
          create(merchant_id, currency, minimum, key) { |amount| check(actor, key, merchant_id, amount, currency) }
        end
      end
      # A replay's stored response is the payout as it was created. The caller
      # acts on its status (a PENDING payout gets a transfer), so answer with
      # the payout as it is now.
      result["payout_id"] ? Payouts.to_h(Payouts.find!(@db, result["payout_id"])) : result
    end

    private

    def create(merchant_id, currency, minimum, workflow_id)
      Merchants.lock_active!(@db, merchant_id)
      destination = Payouts.destination_lookup.call(@db, merchant_id)
      return skipped("no connected account") unless destination
      return skipped("not eligible: #{Array(destination[:reasons]).join(', ')}") unless destination[:eligible]

      paused_until = Bank.paused_until(destination[:bank])
      return skipped("bank details changed, paused until #{paused_until.utc.iso8601}") if paused_until

      claim = Claim.new(@db, merchant_id:, currency:)
      amount = claim.payable
      return skipped("available #{amount} is below the minimum #{minimum}") if amount < minimum
      return skipped("being checked before it is sent") unless yield(amount)

      claim.take(gross: amount, fee: 0, workflow_id:, stripe_account_id: destination[:stripe_account_id],
                 **Bank.columns(destination[:bank]))
    rescue Merchants::Elsewhere
      skipped("the shop lives on another database for now")
    end

    # What is paid is only known here, inside the transaction, so the check is
    # too; it reads through connections of its own. The money stays where it
    # is and goes out with the first run after somebody has said yes.
    def check(actor, key, merchant_id, amount, currency)
      amount = Jwallet::Shared::Money.new(amount_minor: amount, currency:)
      risk = Risk.check(operation: "payout", actor:, key:, amount:, merchant_id:)
      risk.enforce!(@db)
      risk.record
      true
    rescue Risk::Refused
      false
    end

    def skipped(reason) = { "payout_id" => nil, "reason" => reason }
  end
end
