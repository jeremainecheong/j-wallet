# frozen_string_literal: true

require "securerandom"

# Payment links: a merchant sells one thing at a public address, without
# writing code. Each buyer who decides to pay gets an ordinary order that
# carries the link's id, so payments, refunds, limits and webhooks work as
# for any other order.
#
# A link with a quantity counts the units it has given out in taken: one per
# order that is paid or being paid for. Orders takes a unit in the transaction
# that starts a payment and returns it if that payment falls through, always
# after locking the order, so a link never sells more than it has.
module PaymentLinks
  TABLE = Sequel[:orders][:payment_links]
  PRICINGS = %w[FIXED OPEN].freeze
  # No letters or digits that are easily mistaken for each other: people type these off posters.
  CODE_ALPHABET = "23456789abcdefghjkmnpqrstuvwxyz".chars.freeze
  CODE_LENGTH = 10
  # Card networks refuse smaller amounts.
  MIN_AMOUNT = 50
  MAX_AMOUNT = 99_999_999
  # The most a buyer may type for an OPEN link, so a slipped finger stays cheap.
  MAX_CHOSEN_AMOUNT = 1_000_000
  MAX_QUANTITY = 1_000_000
  MAX_TITLE = 80
  MAX_DESCRIPTION = 280
  HELD = %w[APPROVED COMPLETED].freeze

  class NotFound < StandardError; end
  class InvalidRequest < StandardError; end

  module_function

  # Creates a link once per idempotency key. Returns its id.
  def create(db, actor:, key:, merchant_id:, title:, pricing:, currency:, amount: nil, minimum: nil, suggested: nil,
             description: "", quantity: nil, return_url: "")
    price = Pricing.check!(pricing:, amount:, minimum:, suggested:)
    title = Text.title!(title)
    description = Text.description!(description)
    check_quantity!(quantity)
    check_return_url!(return_url)
    raise InvalidRequest, "currency #{currency} is not supported" unless Ledger.supported_currency?(db, currency)

    values = { merchant_id:, title:, description:, currency:, quantity:, return_url:, **price }
    Jwallet::Shared::Db.transaction(db) do
      Idempotency.run(db, actor:, operation: "payment_links.create", key:, params: values) do
        Merchants.lock_payable!(db, merchant_id)
        id = SecureRandom.uuid
        db[TABLE].insert(id:, code: new_code, **values)
        { "id" => id }
      end
    end.fetch("id")
  end

  # One merchant's own link. Another merchant's is reported as missing.
  def find!(db, merchant_id:, id:)
    row = db[TABLE].where(id:, merchant_id:).first if [id, merchant_id].all? { Jwallet::Shared::Ids.uuid?(it) }
    row or raise NotFound, "payment link #{id} not found"
  end

  def find_by_code!(db, code)
    db[TABLE].where(code: code.to_s.downcase).first or raise NotFound, "payment link #{code} not found"
  end

  # Newest first. Returns [rows, has_more].
  def list(db, merchant_id:, limit: 10, starting_after: nil)
    limit = 10 if limit.to_i.zero?
    raise InvalidRequest, "limit must be between 1 and 100" unless limit.between?(1, 100)

    scope = db[TABLE].where(merchant_id: Merchants.find!(db, merchant_id)[:id])
    unless starting_after.to_s.empty?
      cursor = find!(db, merchant_id:, id: starting_after)
      scope = scope.where(Sequel.lit("(created_at, id) < (?, ?)", cursor[:created_at], cursor[:id]))
    end
    rows = scope.reverse(:created_at, :id).limit(limit + 1).all
    [rows.first(limit), rows.length > limit]
  end

  # Paid orders per link, as {id => {count:, amount:}}, before fees and refunds.
  def sales(db, ids)
    totals = [Sequel.function(:count).*.as(:count), Sequel.function(:sum, :amount).as(:amount)]
    rows = db[Orders::TABLE].where(payment_link_id: ids, status: "COMPLETED").group(:payment_link_id)
    found = rows.select(:payment_link_id, *totals).to_h do |row|
      [row[:payment_link_id], { count: row[:count], amount: row[:amount].to_i }]
    end
    ids.to_h { |id| [id, found.fetch(id, { count: 0, amount: 0 })] }
  end

  # Changes what is given and leaves nil alone; quantity 0 removes the limit.
  # Returns the row. Not keyed: repeating it changes nothing more.
  def update(db, merchant_id:, id:, title: nil, description: nil, active: nil, quantity: nil)
    changes = {}
    changes[:title] = Text.title!(title) unless title.nil?
    changes[:description] = Text.description!(description) unless description.nil?
    changes[:status] = active ? "ACTIVE" : "CLOSED" unless active.nil?
    check_quantity!(quantity) unless quantity.nil? || quantity.zero?

    Jwallet::Shared::Db.transaction(db) do
      find!(db, merchant_id:, id:)
      db[TABLE].where(id:).for_update.first
      changes.merge!(limit_to(db, id, quantity)) unless quantity.nil?
      next find!(db, merchant_id:, id:) if changes.empty?

      db[TABLE].where(id:).returning.update(changes).first
    end
  end

  # The buyer decided to pay: creates their order, once per idempotency key.
  # amount is what the page showed them, so a page that is out of date or
  # tampered with cannot order at another price. Returns the order as a Hash.
  def open_order(db, actor:, key:, code:, amount:)
    link = find_by_code!(db, code)
    check_sellable!(link)
    Pricing.check_payment!(link, amount)
    Orders.create(db, actor:, key:, merchant_id: link[:merchant_id], intent: "CAPTURE",
                      amount: Jwallet::Shared::Money.new(amount_minor: amount, currency: link[:currency]),
                      merchant_reference: link[:title], return_url: link[:return_url], payment_link_id: link[:id])
  end

  # OPEN, SOLD_OUT, CLOSED or PAUSED (the merchant cannot take payments now).
  def availability(db, link)
    return "CLOSED" unless link[:status] == "ACTIVE"
    return "SOLD_OUT" if remaining(link)&.zero?

    merchant = Merchants.find!(db, link[:merchant_id])
    eligible = merchant[:status] == "ACTIVE" &&
               Onboarding.status(db, link[:merchant_id])["eligibility"].fetch("accept_payments")["eligible"]
    eligible ? "OPEN" : "PAUSED"
  end

  # nil for no limit.
  def remaining(link) = link[:quantity] && (link[:quantity] - link[:taken])

  # A payment for this locked, still unpaid order is starting. Orders without
  # a link, and links without a limit, take nothing and lock nothing.
  def take_unit!(db, order)
    Jwallet::Shared::Db.require_transaction!(db)
    link_id = order[:payment_link_id] or return
    link = db[TABLE].where(id: link_id).select(:id, :status, :quantity, :taken).first
    raise Orders::NotPayable, "payment link #{link_id} is closed" unless link[:status] == "ACTIVE"
    return if link[:quantity].nil?

    return if db[TABLE].where(id: link_id).where(Sequel[:taken] < :quantity).update(taken: Sequel[:taken] + 1) == 1

    raise Orders::SoldOut, "payment link #{link_id} is sold out"
  end

  # The payment that took a unit for this order fell through.
  def return_unit!(db, order)
    Jwallet::Shared::Db.require_transaction!(db)
    link_id = order[:payment_link_id] or return
    db[TABLE].where(id: link_id).exclude(quantity: nil).update(taken: Sequel[:taken] - 1)
  end

  # Units are not counted while there is no limit, so count them when one is
  # set. SERIALIZABLE makes a payment starting meanwhile wait or retry.
  def limit_to(db, id, quantity)
    return { quantity: nil, taken: 0 } if quantity.zero?

    taken = db[Orders::TABLE].where(payment_link_id: id, status: HELD).count
    raise InvalidRequest, "quantity must be at least #{taken}, the number already sold" if quantity < taken

    { quantity:, taken: }
  end

  def check_sellable!(link)
    raise Orders::NotPayable, "payment link #{link[:id]} is closed" unless link[:status] == "ACTIVE"
    raise Orders::SoldOut, "payment link #{link[:id]} is sold out" if remaining(link)&.zero?
  end

  def check_quantity!(quantity)
    return if quantity.nil? || (quantity.is_a?(Integer) && quantity.between?(1, MAX_QUANTITY))

    raise InvalidRequest, "quantity must be between 1 and #{MAX_QUANTITY}"
  end

  def check_return_url!(url)
    Orders::ReturnUrl.validate!(url)
  rescue Orders::InvalidRequest => e
    raise InvalidRequest, e.message
  end

  # An address nobody can guess, and anybody can type.
  def new_code = Array.new(CODE_LENGTH) { CODE_ALPHABET.sample(random: SecureRandom) }.join
  private_class_method :limit_to, :check_sellable!, :check_quantity!, :check_return_url!
end
