# frozen_string_literal: true

module Deals
  # A buyer decides to buy a deal: makes the order that sells it. The prepaid
  # pack hands over the money when that order is paid.
  class Purchase
    # Final for the key: a buyer told no must not find an order to pay later.
    REFUSALS = { Refused => %i[code] }.freeze

    def initialize(db)
      @db = db
    end

    # Returns the order's id.
    def call(actor:, key:, offer_id:, buyer_id:)
      params = { offer_id:, buyer_id: }
      Idempotency.settle(@db, actor:, operation: "deals.buy", key:, params:, refusals: REFUSALS) do
        BuyerAccounts.find!(@db, buyer_id)
        offer = offer!(offer_id)
        merchant = Merchants.lock_payable!(@db, offer[:merchant_id])
        check_room!(offer, buyer_id)
        { "order_id" => sell(offer, merchant, buyer_id) }
      end.fetch("order_id")
    end

    private

    # Shared lock: a deal being stopped waits for purchases under way.
    def offer!(id)
      offer = @db[OFFERS].where(id:).for_share.first if Jwallet::Shared::Ids.uuid?(id)
      raise NotFound, "deal #{id} not found" unless offer
      raise Refused, "deal_gone" unless offer[:status] == "ACTIVE"

      offer
    end

    def check_room!(offer, buyer_id)
      held = Prepaid.usable(@db, merchant_id: offer[:merchant_id], buyer_id:, currency: offer[:currency]).sum { it[:balance] }
      raise Refused, "deal_too_much_held" if held + offer[:value] > MAX_HELD
    end

    def sell(offer, merchant, buyer_id)
      order, credit = Prepaid.sell_within(@db, merchant:, kind: "DEAL", paid: offer[:price], value: offer[:value],
                                               currency: offer[:currency], buyer_id:, name: Deals.name(offer))
      @db[SALES].insert(order_id: order[:id], offer_id: offer[:id], merchant_id: merchant[:id], buyer_id:, credit_id: credit[:id])
      order[:id]
    end
  end
end
