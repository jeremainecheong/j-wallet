# frozen_string_literal: true

module MoneyRequests
  # Pays one request: the transfer and the request's new state commit
  # together. The request row is locked first, so paying twice at once, or
  # paying while the asker takes it back, has exactly one outcome.
  class Pay
    OPERATION = "money_requests.pay"

    def initialize(db)
      @db = db
    end

    def call(actor:, key:, request_id:, buyer_id:)
      wallets = wallets(request_id, buyer_id)
      Jwallet::Shared::Db.transaction(@db) do
        Idempotency.run(@db, actor:, operation: OPERATION, key:, params: { request_id:, buyer_id: }) do
          request = MoneyRequests.lock!(@db, request_id)
          next { "transfer_id" => request[:transfer_id] } if request[:status] == "PAID"

          MoneyRequests.closed!(request) unless MoneyRequests.state(request) == "OPEN"
          { "transfer_id" => settle(request, wallets) }
        end
      end
    end

    private

    # Opening a wallet is a transaction of its own, so it comes first. Someone
    # else's request reads as missing.
    def wallets(request_id, buyer_id)
      email = BuyerAccounts.find!(@db, buyer_id).fetch("email")
      request = Jwallet::Shared::Ids.uuid?(request_id) && @db[REQUESTS].where(id: request_id, payer_email: email).first
      raise NotFound, "request not found" unless request

      [buyer_id, request[:requester_id]].map { |owner_id| Wallet.open(@db, owner_id:, currency: request[:currency]) }
    end

    def settle(request, wallets)
      from_wallet_id, to_wallet_id = wallets
      amount = Jwallet::Shared::Money.new(amount_minor: request[:amount], currency: request[:currency])
      transfer_id = Wallet.transfer_within(@db, from_wallet_id:, to_wallet_id:, amount:).fetch("transfer_id")
      @db[REQUESTS].where(id: request[:id]).update(status: "PAID", transfer_id:, resolved_at: Sequel.function(:now))
      transfer_id
    end
  end
end
