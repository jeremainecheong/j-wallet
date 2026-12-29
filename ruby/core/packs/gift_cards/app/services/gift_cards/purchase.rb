# frozen_string_literal: true

module GiftCards
  # Somebody decides to buy a gift card: makes the order that sells it.
  class Purchase
    NAME = 60
    MESSAGE = 200
    # Characters that hide or reorder text, and anything a mail app would turn
    # into a link: the words travel under jwallet's name to somebody who may
    # not know the sender.
    HIDDEN = /[[\p{Cc}\p{Bidi_Control}]&&[^\n]]/
    LINK = %r{://|\bwww\.|[\p{L}\p{N}_-]\.(?:\p{Ll}{2,}|\p{Lu}{2,})(?!\p{L})}

    def initialize(db)
      @db = db
    end

    # Returns the order's id.
    def call(actor:, key:, shop_code:, amount:, buyer_id:, words:)
      words = self.class.clean(**words)
      raise InvalidRequest, "a gift card is worth #{AMOUNTS.min} to #{AMOUNTS.max}" unless AMOUNTS.cover?(amount)

      Jwallet::Shared::Db.transaction(@db) do
        params = { shop_code:, amount:, buyer_id:, **words }
        Idempotency.run(@db, actor:, operation: "gift_cards.buy", key:, params:) do
          BuyerAccounts.find!(@db, buyer_id) if buyer_id
          { "order_id" => sell(GiftCards.selling!(@db, code: shop_code), amount, buyer_id, words) }
        end
      end.fetch("order_id")
    end

    # The words as they are kept.
    def self.clean(from_name: "", to_name: "", message: "", to_email: nil)
      from_name, to_name = [from_name, to_name].map { tidy(it).tr("\n", " ") }
      message = tidy(message)
      raise InvalidRequest, "a name has at most #{NAME} characters" if [from_name, to_name].any? { it.length > NAME }
      raise InvalidRequest, "a message has at most #{MESSAGE} characters" if message.length > MESSAGE
      raise InvalidRequest, "a gift card cannot say a web address" if [from_name, to_name, message].any? { LINK.match?(it) }

      { from_name:, to_name:, message:, to_email: address(to_email) }
    end

    def self.tidy(text) = text.to_s.gsub("\r\n", "\n").gsub(HIDDEN, " ").squeeze(" ").gsub(/\n{2,}/, "\n").strip

    def self.address(text)
      return if text.to_s.strip.empty?

      BuyerAccounts.normalize_email(text)
    rescue BuyerAccounts::InvalidRequest
      raise InvalidRequest, "to_email is not an email address"
    end
    private_class_method :tidy, :address

    private

    def sell(shop, amount, buyer_id, words)
      merchant = Merchants.lock_payable!(@db, shop[:merchant_id])
      paid = Jwallet::Shared::Money.new(amount_minor: amount, currency: shop[:currency])
      order, credit = Prepaid.sell!(@db, merchant_id: merchant[:id], kind: "GIFT_CARD", paid:, value: amount, name: name(paid))
      code = GiftCards.new_code(CODE_LENGTH)
      @db[CARDS].insert(credit_id: credit[:id], merchant_id: merchant[:id], order_id: order[:id], buyer_id:, last4: code[-4..],
                        **words)
      @db[CODES].insert(code:, credit_id: credit[:id])
      order[:id]
    end

    def name(paid)
      amount = format("%.2f", paid.amount_minor / 100.0).delete_suffix(".00")
      "#{paid.currency == 'USD' ? '$' : "#{paid.currency} "}#{amount} gift card"
    end
  end
end
