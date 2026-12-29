# frozen_string_literal: true

module GiftCards
  # One card with what is left on it and the shop it is for. A card that is not
  # paid for is missing to whoever types its code.
  module Card
    COLUMNS = [*%i[credit_id order_id from_name to_name message to_email buyer_id last4].map { Sequel[:g][it] },
               *%i[merchant_id currency value balance held owner_id status].map { Sequel[:c][it] },
               :code, Sequel[:m][:name].as(:merchant_name)].freeze

    module_function

    def by_code!(db, code)
      plain = GiftCards.normal(code)
      row = cards(db).where(code: plain).exclude(Sequel[:c][:status] => "WAITING").first if plain
      row or raise NotFound, "no gift card has this code"
    end

    def by_order!(db, order_id)
      row = cards(db).where(Sequel[:g][:order_id] => order_id).first if Jwallet::Shared::Ids.uuid?(order_id)
      row or raise NotFound, "order #{order_id} sold no gift card"
    end

    def cards(db)
      credits = Prepaid::CREDITS.as(:c)
      db[CARDS.as(:g)].join(credits, id: Sequel[:g][:credit_id]).join(Merchants::TABLE.as(:m), id: Sequel[:c][:merchant_id])
                      .join(CODES.as(:k), credit_id: Sequel[:g][:credit_id])
                      .select(*COLUMNS)
    end
    private_class_method :cards
  end
end
