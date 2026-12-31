# frozen_string_literal: true

require "securerandom"

# Prepaid deals: a shop sells its regulars more than they pay for, such as
# $55 to spend for $50. The rules, in one place:
#
# - What was bought can be spent only at the shop that sold it, and the shop
#   pays for the extra.
# - The shop is paid as the money is spent, not when the deal is sold. Until
#   then it is set aside for the customer.
# - It never runs out: neither what was paid nor the extra.
# - A refund returns the unspent share of what was paid. After $11 of a $55
#   deal that cost $50, that is $40.
# - Terms never change. A shop stops a deal and makes another.
# - "10 flat whites for the price of 9" is the same deal put in things. What the
#   customer holds is still money, so they can also have a tea.
# - Only a signed-in buyer can hold prepaid money, so only they can buy a deal.
#
# The prepaid pack holds the money and keeps these rules; this pack decides
# what is on offer.
module Deals
  OFFERS = Sequel[:deals][:offers]
  SALES = Sequel[:deals][:sales]
  # A customer chooses between these at a counter.
  MAX_ACTIVE = 4
  # The most one buyer may have waiting at one shop, should it close.
  MAX_HELD = 100_000

  class NotFound < StandardError; end
  class InvalidRequest < StandardError; end

  # The deal cannot be made or bought. code says why.
  class Refused < StandardError
    MESSAGES = {
      "deal_gone" => "this deal is no longer on offer",
      "deal_too_much_held" => "the buyer already holds as much here as one buyer may",
      "deal_too_many" => "a shop has at most #{MAX_ACTIVE} deals at a time"
    }.freeze

    attr_reader :code

    def initialize(code)
      @code = code
      super(MESSAGES.fetch(code))
    end
  end

  module_function

  # Puts a deal on offer once per idempotency key. Returns its row.
  def create(db, actor:, key:, merchant_id:, **terms)
    terms = Terms.check!(**terms)
    raise InvalidRequest, "currency #{terms[:currency]} is not supported" unless Ledger.supported_currency?(db, terms[:currency])

    id = Jwallet::Shared::Db.transaction(db) do
      Idempotency.run(db, actor:, operation: "deals.create", key:, params: { merchant_id:, **terms }) do
        Merchants.find!(db, merchant_id)
        Features.require!("deals", merchant_id)
        # The merchant's row is what two people adding a deal at once wait on.
        db[Merchants::TABLE].where(id: merchant_id).for_update.get(:id)
        raise Refused, "deal_too_many" if active(db, merchant_id).count >= MAX_ACTIVE

        { "id" => db[OFFERS].returning(:id).insert(merchant_id:, created_by: actor, **terms).first[:id] }
      end
    end.fetch("id")
    find!(db, merchant_id:, id:)
  end

  # One merchant's own deal. Another merchant's is reported as missing.
  def find!(db, merchant_id:, id:)
    row = db[OFFERS].where(id:, merchant_id:).first if [id, merchant_id].all? { Jwallet::Shared::Ids.uuid?(it) }
    row or raise NotFound, "deal #{id} not found"
  end

  # On offer first, cheapest first.
  def list(db, merchant_id:)
    Merchants.find!(db, merchant_id)
    db[OFFERS].where(merchant_id:).order(:status, :price, Sequel.desc(:created_at)).limit(100).all
  end

  # What a customer of the shop can buy now, cheapest first. Nothing beside
  # an order (paying_for) that sells prepaid money itself, a deal or a gift card.
  def on_offer(db, merchant_id:, currency:, paying_for: nil)
    return [] unless Jwallet::Shared::Ids.uuid?(merchant_id) && Features.use?("deals", merchant_id)
    return [] if Jwallet::Shared::Ids.uuid?(paying_for) && db[Orders::TABLE].where(id: paying_for).exclude(prepaid_kind: nil).any?

    active(db, merchant_id).where(currency:).order(:price, :id).all
  end

  # [{merchant_id:, name:, currency:, held:, frozen:, offers:}]: where the buyer has
  # something to spend, and what the shops they bought from lately sell ahead.
  def shops_of(db, buyer_id) = BuyerShops.call(db, buyer_id)

  # Nobody can buy it from now on; whoever did keeps what they have. Repeating
  # it changes nothing. Returns the row.
  def stop(db, merchant_id:, id:)
    find!(db, merchant_id:, id:)
    Jwallet::Shared::Db.transaction(db) { db[OFFERS].where(id:).returning.update(status: "STOPPED").first }
  end

  # {offer id => {sold:, taken:, unspent:}}. See Results.
  def results(db, ids) = Results.call(db, ids)

  # Makes the order that sells a deal, once per idempotency key. Returns the
  # order's id; the buyer holds the value once it is paid.
  def buy(db, actor:, key:, offer_id:, buyer_id:) = Purchase.new(db).call(actor:, key:, offer_id:, buyer_id:)

  # "$55 to spend for $50" or "Flat white, 10 for the price of 9", as orders and receipts name it.
  def name(offer)
    return "#{offer[:item]}, #{offer[:pieces]} for the price of #{offer[:paid_pieces]}" if offer[:item]

    "#{amount(offer, :value)} to spend for #{amount(offer, :price)}"
  end

  def amount(offer, column)
    text = Kernel.format("%.2f", offer[column] / 100.0).delete_suffix(".00")
    offer[:currency] == "USD" ? "$#{text}" : "#{offer[:currency]} #{text}"
  end

  def active(db, merchant_id) = db[OFFERS].where(merchant_id:, status: "ACTIVE")
  private_class_method :active, :amount
end
