# frozen_string_literal: true

require "securerandom"

# Gift cards: somebody pays a shop and gives the money to somebody else to spend
# there. The rules, in one place:
#
# - A shop switches them on, and gets a page that sells them.
# - Any amount between $5 and $500. What is paid is what it is worth. It never
#   runs out and works only at the shop that sold it.
# - No account is needed to buy one or to spend one.
# - A card is opened by its code. Whoever has the code can spend it, until
#   somebody saves the card to their wallet; from then on it is only theirs.
# - The code is shown to whoever bought the card and whoever it is given to,
#   never to the shop, which sees the last four characters.
# - Nothing works before the card is paid for.
#
# The prepaid pack holds the money: spending in parts, refunds and disputes are
# its rules.
module GiftCards
  SHOPS = Sequel[:gifts][:shops]
  CARDS = Sequel[:gifts][:cards]
  CODES = Sequel[:gifts][:codes]
  AMOUNTS = (500..50_000)
  CODE_LENGTH = 16
  # How many the shop's list shows.
  LISTED = 100

  class NotFound < StandardError; end
  class InvalidRequest < StandardError; end

  # A card cannot be saved or used. code says why.
  class Refused < StandardError
    MESSAGES = {
      "gift_claimed" => "somebody has saved this gift card to their wallet",
      "gift_checking" => "the payment for this gift card is being checked",
      "gift_empty" => "nothing is left on this gift card",
      "gift_gone" => "this gift card was cancelled",
      "gift_other_shop" => "this gift card is for another shop",
      "gift_not_here" => "gift cards cannot pay for this"
    }.freeze

    attr_reader :code

    def initialize(code)
      @code = code
      super(MESSAGES.fetch(code))
    end
  end

  module_function

  # Whether a shop sells them, and the code of its page: {merchant_id:, code:, currency:, enabled:}.
  # One that never did has no code yet.
  def shop(db, merchant_id)
    Merchants.find!(db, merchant_id)
    db[SHOPS].where(merchant_id:).first || { merchant_id:, code: "", currency: "USD", enabled: false }
  end

  # Cards already sold go on working when a shop stops selling them. Its page keeps its address.
  def set_shop(db, merchant_id:, enabled:)
    Merchants.find!(db, merchant_id)
    Features.require!("gift_cards", merchant_id) if enabled
    now = Sequel::CURRENT_TIMESTAMP
    Jwallet::Shared::Db.transaction(db) do
      db[SHOPS].returning.insert_conflict(target: :merchant_id, update: { enabled:, updated_at: now })
               .insert(merchant_id:, code: new_code(PaymentLinks::CODE_LENGTH), enabled:).first
    end
  end

  # The shop whose page this is, or a merchant's own: {merchant_id:, name:, code:, currency:}. Missing while it sells none.
  def selling!(db, code: nil, merchant_id: nil)
    by = merchant_id ? { merchant_id: } : { code: code.to_s }
    known = merchant_id.nil? || Jwallet::Shared::Ids.uuid?(merchant_id)
    if known
      found = db[SHOPS].join(Merchants::TABLE.as(:m), id: :merchant_id).where(by).where(enabled: true)
                       .select(:merchant_id, :name, :code, Sequel[:shops][:currency]).first
    end
    return found if found && Features.use?("gift_cards", found[:merchant_id])

    raise NotFound, "this shop sells no gift cards"
  end

  # Makes the order that sells a card, once per idempotency key. words are
  # from_name, to_name, message and to_email. Returns the order's id.
  def buy(db, actor:, key:, shop_code:, amount:, buyer_id: nil, **words)
    Purchase.new(db).call(actor:, key:, shop_code:, amount:, buyer_id:, words:)
  end

  # A card by its code, as a person would type it. See Card for what it says.
  def find!(db, code) = Card.by_code!(db, code)

  # The card an order sold, with its code.
  def sold!(db, order_id) = Card.by_order!(db, order_id)

  # Saves a card to a buyer's wallet. Doing it again changes nothing. Returns the card.
  def claim(db, code:, buyer_id:)
    BuyerAccounts.find!(db, buyer_id)
    Jwallet::Shared::Db.transaction(db) do
      card = find!(db, code)
      raise Refused, "gift_gone" if card[:status] == "CANCELLED"

      hand_over!(db, card, buyer_id)
    end
    find!(db, code)
  end

  # Puts a card on an order that nobody has started to pay. A buyer who is
  # signed in saves it to their wallet with that; anyone else pays this order
  # with it and leaves the rest on the card. Returns the order's row.
  def use(db, order_id:, code:, buyer_id: nil)
    Jwallet::Shared::Db.transaction(db) do
      card = find!(db, code)
      # The order before the credit, as everywhere.
      order = Orders.lock_unpaid!(db, order_id)
      check!(card, order, buyer_id)
      next Prepaid.add!(db, order_id:, credit_id: card[:credit_id]) unless buyer_id

      hand_over!(db, card, buyer_id)
      Prepaid.use!(db, order_id:, buyer_id:)
    end
  end

  # Takes every card off an unpaid order. Returns the order's row.
  def remove(db, order_id:)
    Jwallet::Shared::Db.transaction(db) { Prepaid.put!(db, order_id:, credit_ids: []) }
  end

  # What a shop sold: {cards: newest first, sold:, taken:, unspent:} in one currency.
  def results(db, merchant_id) = Results.call(db, merchant_id)

  # "abcd-2345-..." and "ABCD 2345 ..." are the same code. nil when it cannot be one.
  def normal(code)
    plain = code.to_s.downcase.gsub(/[\s-]/, "")
    plain if plain.length == CODE_LENGTH && plain.chars.all? { PaymentLinks::CODE_ALPHABET.include?(it) }
  end

  def new_code(length) = Array.new(length) { PaymentLinks::CODE_ALPHABET.sample(random: SecureRandom) }.join

  def check!(card, order, buyer_id)
    raise Refused, "gift_other_shop" unless card[:merchant_id] == order[:merchant_id] && card[:currency] == order[:currency]
    raise Refused, "gift_not_here" unless Prepaid.accepted?(order)

    usable!(card, buyer_id)
    raise Refused, "gift_empty" if card[:balance].zero?
  end

  def usable!(card, buyer_id)
    raise Refused, "gift_claimed" if card[:owner_id] && card[:owner_id] != buyer_id
    raise Refused, "gift_checking" if card[:status] == "FROZEN"
    raise Refused, "gift_gone" if card[:status] == "CANCELLED"
  end

  def hand_over!(db, card, buyer_id)
    raise Refused, "gift_claimed" unless card[:owner_id] == buyer_id || Prepaid.claim!(db, id: card[:credit_id],
                                                                                           owner_id: buyer_id)

    db[CARDS].where(credit_id: card[:credit_id], claimed_at: nil).update(claimed_at: Sequel::CURRENT_TIMESTAMP)
  end
  private_class_method :check!, :usable!, :hand_over!
end
