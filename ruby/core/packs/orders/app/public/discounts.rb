# frozen_string_literal: true

# Discount codes: a shop makes a code, a customer types it at checkout and pays
# less. The rules, in one place:
#
# - A code lowers the price of an order nobody has started to pay. The order's
#   amount becomes what the customer pays, so fees, refunds, rewards and limits
#   follow from that and need to know nothing about codes.
# - One code per order. It never reduces a tip, and always leaves enough for a
#   card to be charged.
# - Shares are rounded down to the cent.
# - Typing a code reserves nothing. Its use is counted when a payment starts and
#   given back if that payment falls through; a refund does not give it back.
# - Terms never change. A shop stops a code and makes another.
#
# Orders calls claim! and give_back! under its lock on the order row.
module Discounts
  TABLE = Sequel[:orders][:discounts]
  USES = Sequel[:orders][:discount_uses]
  MAX_ACTIVE = 200

  class NotFound < StandardError; end
  class InvalidRequest < StandardError; end

  # The code cannot be used on this order. code says why.
  class Refused < StandardError
    attr_reader :code

    def initialize(message, code:)
      super(message)
      @code = code
    end
  end

  module_function

  # Creates a code once per idempotency key. Returns its row.
  def create(db, actor:, key:, merchant_id:, terms:)
    terms = Terms.check!(terms)
    raise InvalidRequest, "currency #{terms[:currency]} is not supported" unless Ledger.supported_currency?(db, terms[:currency])

    params = { merchant_id:, **terms, expires_at: terms[:expires_at]&.utc&.iso8601 }
    id = Jwallet::Shared::Db.transaction(db) do
      Idempotency.run(db, actor:, operation: "discounts.create", key:, params:) do
        Merchants.find!(db, merchant_id)
        Features.require!("discounts", merchant_id)
        make_room!(db, merchant_id, terms[:code])
        { "id" => db[TABLE].returning(:id).insert(merchant_id:, created_by: actor, **terms).first[:id] }
      end
    end.fetch("id")
    find!(db, merchant_id:, id:)
  end

  # One merchant's own code. Another merchant's is reported as missing.
  def find!(db, merchant_id:, id:)
    row = db[TABLE].where(id:, merchant_id:).first if [id, merchant_id].all? { Jwallet::Shared::Ids.uuid?(it) }
    row or raise NotFound, "discount #{id} not found"
  end

  # Codes that work first, then newest first.
  def list(db, merchant_id:, limit: MAX_ACTIVE)
    Merchants.find!(db, merchant_id)
    db[TABLE].where(merchant_id:).order(:status, Sequel.desc(:created_at)).limit(limit).all
  end

  RESULTS = %i[uses sales given].freeze

  # {id => {uses:, sales:, given:}} from paid orders, before refunds.
  def results(db, ids)
    rows = db[Orders::TABLE].where(discount_id: ids, status: "COMPLETED").group(:discount_id)
    found = rows.select(:discount_id, Sequel.function(:count).*.as(:uses), Sequel.function(:sum, :amount).as(:sales),
                        Sequel.function(:sum, :discount_amount).as(:given)).as_hash(:discount_id)
    ids.to_h { |id| [id, RESULTS.to_h { |name| [name, found.dig(id, name).to_i] }] }
  end

  # Nobody can use it from now on, including orders that have it but are not
  # being paid. Repeating it changes nothing. Returns the row.
  def stop(db, merchant_id:, id:)
    find!(db, merchant_id:, id:)
    Jwallet::Shared::Db.transaction(db) { db[TABLE].where(id:).returning.update(status: "STOPPED").first }
  end

  # Puts a code on an order that nobody has started to pay, in place of any it
  # had. buyer_id is nil before sign-in. Returns the order's row.
  def apply(db, order_id:, code:, buyer_id: nil)
    Jwallet::Shared::Db.transaction(db) do
      order = Orders.lock_unpaid!(db, order_id)
      found = { merchant_id: order[:merchant_id], code: Terms.tidy(code), status: "ACTIVE" }
      discount = db[TABLE].where(found).first if Features.use?("discounts", order[:merchant_id])
      raise Refused.new("no such code", code: "discount_unknown") unless discount

      put!(db, order, discount, buyer_id)
    end
  end

  # Takes the code off again. Returns the order's row.
  def remove(db, order_id:)
    Jwallet::Shared::Db.transaction(db) { Orders.reprice!(db, Orders.lock_unpaid!(db, order_id), nil) }
  end

  # The code on one unpaid order moves to the order that replaces it, if it
  # still works. Returns the new order's row.
  def carry_over!(db, from:, to:)
    return to unless from && from[:discount_id]

    put!(db, to, db[TABLE].where(id: from[:discount_id]).first, nil, trusted: true)
  rescue Refused
    to
  end

  # --- For Orders, inside the transaction that starts or ends a payment ------

  # A payment for this locked order is starting: counts the code's use, or
  # refuses the payment because the price it was shown no longer stands. The
  # block, if any, returns who pays.
  def claim!(db, order)
    Jwallet::Shared::Db.require_transaction!(db)
    id = order[:discount_id] or return
    discount = db[TABLE].where(id:).first
    buyer_id = yield if block_given?
    check_open!(db, discount, buyer_id)
    if discount[:max_uses] && db[TABLE].where(id:).where(Sequel[:uses] < :max_uses).update(uses: Sequel[:uses] + 1) != 1
      raise Refused.new("used up", code: "discount_used_up")
    end

    db[USES].insert(order_id: order[:id], discount_id: id, buyer_id:)
  rescue Refused => e
    raise Orders::DiscountGone, "code #{order[:discount_code]} can no longer be used: #{e.message}"
  end

  # The payment that claimed it fell through.
  def give_back!(db, order)
    Jwallet::Shared::Db.require_transaction!(db)
    id = order[:discount_id] or return
    return if db[USES].where(order_id: order[:id]).delete.zero?

    db[TABLE].where(id:).exclude(max_uses: nil).update(uses: Sequel[:uses] - 1)
  end

  # trusted: the customer was checked when they typed it, and is again when they pay.
  def put!(db, order, discount, buyer_id, trusted: false)
    # Subscriptions have prices of their own, and count on being paid in full.
    raise Refused.new("a subscription's payment", code: "discount_unknown") if order[:subscription_charge_id]
    # So do invoices: what a customer owes is what the shop wrote down.
    raise Refused.new("an invoice's payment", code: "discount_unknown") if order[:invoice_id]
    # Its value is a promise of money, not a price.
    raise Refused.new("a sale of prepaid money", code: "discount_unknown") if order[:prepaid_kind]

    check_open!(db, discount, buyer_id, customer: !trusted)
    raise Refused.new("used up", code: "discount_used_up") if discount[:max_uses] && discount[:uses] >= discount[:max_uses]
    raise Refused.new("another currency", code: "discount_unknown") unless discount[:currency] == order[:currency]

    Orders.reprice!(db, order, discount, off: Terms.off!(discount, Orders.price_before_discount(order)))
  end

  def check_open!(db, discount, buyer_id, customer: true)
    raise Refused.new("stopped", code: "discount_unknown") unless discount[:status] == "ACTIVE"
    raise Refused.new("expired", code: "discount_expired") if discount[:expires_at] && discount[:expires_at] <= Time.now
    return unless customer && discount[:once_per_customer]
    raise Refused.new("one per customer, so sign in first", code: "discount_sign_in") unless buyer_id
    return if db[USES].where(discount_id: discount[:id], buyer_id:).empty?

    raise Refused.new("already used by this customer", code: "discount_already_used")
  end

  # A code may be used again once the one before it has run out.
  def make_room!(db, merchant_id, code)
    active = db[TABLE].where(merchant_id:, status: "ACTIVE")
    active.where(code:).where { expires_at <= Sequel::CURRENT_TIMESTAMP }.update(status: "STOPPED")
    raise InvalidRequest, "you already have a code #{code}" unless active.where(code:).empty?
    raise InvalidRequest, "a shop can have at most #{MAX_ACTIVE} codes; stop one first" if active.count >= MAX_ACTIVE
  end
  private_class_method :put!, :check_open!, :make_room!
end
