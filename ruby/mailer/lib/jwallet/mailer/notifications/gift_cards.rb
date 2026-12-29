# frozen_string_literal: true

module Jwallet
  module Mailer
    class Notifications
      # A gift card on its way: to whoever it is for, and to whoever bought it.
      # Purchases calls it, next to the receipt.
      module GiftCards
        HANDLERS = {}.freeze

        private

        def gift_card(order, legs)
          card = @db[Sequel[:gifts][:cards]].join(Sequel[:gifts][:codes],
                                                  credit_id: :credit_id).where(order_id: order[:id]).first or return []

          data = { **order.slice(:merchant, :currency), amount_minor: order[:amount],
                                                        **card.slice(:from_name, :to_name, :message) }
          secrets = { code: card[:code] }
          sent = to_payer(legs, "gift_card_bought", "gift_card_bought/#{order[:id]}", secrets:, **data, to_email: card[:to_email])
          return [sent] unless card[:to_email]

          [sent,
           Queue.enqueue(@db, template: "gift_card", to: card[:to_email], dedupe_key: "gift_card/#{order[:id]}", secrets:, data:)]
        end
      end
    end
  end
end
