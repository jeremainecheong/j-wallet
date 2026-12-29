# frozen_string_literal: true

module MoneyRequests
  # Pays one request: the transfer and the request's new state commit
  # together. The request row is locked first, so paying twice at once, or
  # paying while the asker takes it back, has exactly one outcome.
  class Pay
    OPERATION = "money_requests.pay"
    # Final for the key, as for any transfer: see Idempotency.settle.
    REFUSALS = { Ledger::InsufficientFunds => %i[ledger_account_id], Identity::LimitExceeded => %i[code message],
                 **Risk::REFUSALS }.freeze

    def initialize(db)
      @db = db
    end

    def call(actor:, key:, request_id:, buyer_id:)
      wallets, amount = wallets(request_id, buyer_id)
      risk = Risk.check(operation: "transfer", actor:, key:, amount:, from_wallet_id: wallets.first, to_wallet_id: wallets.last)
      result = Idempotency.settle(@db, actor:, operation: OPERATION, key:, params: { request_id:, buyer_id: },
                                       refusals: REFUSALS) do
        request = MoneyRequests.lock!(@db, request_id)
        next { "transfer_id" => request[:transfer_id] } if request[:status] == "PAID"

        MoneyRequests.closed!(request) unless MoneyRequests.state(request) == "OPEN"
        { "transfer_id" => settle(request, wallets) { risk.enforce!(@db) } }
      end
      risk.record(result["transfer_id"])
      result
    end

    private

    # Opening a wallet is a transaction of its own, so it comes first. Someone
    # else's request reads as missing.
    def wallets(request_id, buyer_id)
      email = BuyerAccounts.find!(@db, buyer_id).fetch("email")
      request = Jwallet::Shared::Ids.uuid?(request_id) && @db[REQUESTS].where(id: request_id, payer_email: email).first
      raise NotFound, "request not found" unless request

      [[buyer_id, request[:requester_id]].map { |owner_id| Wallet.open(@db, owner_id:, currency: request[:currency]) },
       amount_of(request)]
    end

    def amount_of(request) = Jwallet::Shared::Money.new(amount_minor: request[:amount], currency: request[:currency])

    def settle(request, wallets, &)
      from_wallet_id, to_wallet_id = wallets
      transfer_id = Wallet.transfer_within(@db, from_wallet_id:, to_wallet_id:, amount: amount_of(request),
                                           &).fetch("transfer_id")
      @db[REQUESTS].where(id: request[:id]).update(status: "PAID", transfer_id:, resolved_at: Sequel.function(:now))
      transfer_id
    end
  end
end
