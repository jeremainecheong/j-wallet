# frozen_string_literal: true

# Prepaid money: a customer pays a shop now and spends it there later, as a gift
# card or a deal ("pay $50, get $55"). The rules, in one place:
#
# - Until it is spent it is owed to whoever holds it, not the shop's income. It
#   waits in a ledger account of its own per shop, which always holds what the
#   shop's credits add up to (reconciliation checks it).
# - Selling one is an ordinary order, paid by card or balance, with the usual fee.
#   Once that is paid the full value moves from the shop's pending money to that
#   account, so what a deal adds on top is the shop's own money. Spending it
#   moves the money back, without a second fee.
# - It can cover part of an order; a card or balance pays the rest, never less
#   than a card can be charged. A discount code comes first, then this, then a
#   reward on what is left.
# - Putting it on an order reserves nothing. It is set aside when a payment
#   starts, and freed if that payment falls through.
# - A refund of what was bought returns money first and prepaid money after it.
#   A refund of the sale itself is at most the unspent share of what was paid.
# - While the payment that bought it is disputed it cannot be spent. If the
#   dispute is lost, what is left goes back to the shop, which lost the payment.
# - It never expires. It cannot buy more prepaid money.
#
# Everything here runs inside the caller's transaction. Locks follow core's
# order: ... wallets -> reward member -> credits (exclusive, by id) -> ledger balances.
module Prepaid
  CREDITS = Sequel[:prepaid][:credits]
  USES = Sequel[:prepaid][:uses]
  ACCOUNT = "prepaid"
  KINDS = %w[GIFT_CARD DEAL].freeze
  # The least a card can be charged, so the least left to pay unless it is nothing.
  LEAST_LEFT = 50

  class NotFound < StandardError; end
  class InvalidRequest < StandardError; end
  # A credit on the order is no longer worth what the buyer was shown.
  class Gone < Orders::NotPayable; end

  module_function

  # Everything a buyer holds or has used up, newest first.
  def of_buyer(db, owner_id)
    return [] unless Jwallet::Shared::Ids.uuid?(owner_id)

    db[CREDITS].where(owner_id:).exclude(status: "WAITING").reverse(:created_at).limit(100).all
  end

  # The order that sells a credit, and the credit, which works once the order is
  # paid. paid is a Money, value what it will buy in minor units. owner_id nil
  # is for whoever claims it. order takes more of Orders.create_within's
  # options. Returns [order row, credit row].
  def sell!(db, merchant_id:, kind:, paid:, value:, name:, owner_id: nil, order: {})
    raise InvalidRequest, "kind must be one of #{KINDS.join(', ')}" unless KINDS.include?(kind)
    raise InvalidRequest, "a credit cannot be worth less than it costs" if value < paid.amount_minor

    # No tax: that is due when it is spent.
    line = { kind: "GIFT_CARD", name:, quantity: 1, amount: paid.amount_minor, tax: 0 }
    sale = Orders.create_within(db, merchant_id:, intent: "CAPTURE", amount: paid, merchant_reference: name,
                                    prepaid_kind: kind, lines: [line], **order)
    credit = db[CREDITS].returning.insert(merchant_id: sale[:merchant_id], kind:, currency: paid.currency, value:, owner_id:,
                                          paid: paid.amount_minor, order_id: sale[:id]).first
    [sale, credit]
  end

  def find!(db, id)
    row = db[CREDITS].where(id:).first if Jwallet::Shared::Ids.uuid?(id)
    row or raise NotFound, "prepaid credit #{id} not found"
  end

  # What a buyer can spend at a shop, oldest first.
  def usable(db, merchant_id:, owner_id:, currency:)
    return [] unless [merchant_id, owner_id].all? { Jwallet::Shared::Ids.uuid?(it) }

    db[CREDITS].where(owner_id:, merchant_id:, currency:, status: "ACTIVE").where { balance > 0 } # rubocop:disable Style/NumericPredicate
               .order(:created_at, :id).all
  end

  # What a buyer has left at each shop: [{merchant_id:, currency:, held:, frozen:}].
  # frozen is the part that cannot be spent while its payment is looked into.
  def held_by(db, owner_id)
    return [] unless Jwallet::Shared::Ids.uuid?(owner_id)

    frozen = Sequel.function(:sum, :balance).filter(status: "FROZEN")
    db[CREDITS].where(owner_id:, status: %w[ACTIVE FROZEN]).group(:merchant_id, :currency)
               .having { sum(:balance) > 0 } # rubocop:disable Style/NumericPredicate
               .select(:merchant_id, :currency, Sequel.function(:sum, :balance).cast(:int8).as(:held),
                       Sequel.function(:coalesce, frozen, 0).cast(:int8).as(:frozen)).all
  end

  # The most a refund of its sale can return: the unspent share of what was
  # paid, rounded down. $44 left of a $55 deal sold for $50 returns $40.
  def refundable(credit) = credit[:balance] * credit[:paid] / credit[:value]

  # The same for one buyer's own credits: another's are reported as missing.
  def put_own!(db, order_id:, credit_ids:, buyer_id:)
    ids = credit_ids.uniq.select { Jwallet::Shared::Ids.uuid?(it) }
    own = db[CREDITS].where(id: ids, owner_id: buyer_id).count if Jwallet::Shared::Ids.uuid?(buyer_id)
    raise NotFound, "prepaid credit not found" unless credit_ids.empty? || own == credit_ids.uniq.size

    put!(db, order_id:, credit_ids:)
  end

  # Works out afresh what an unpaid order takes from prepaid money: first the
  # unclaimed credits put on it by their code, then with use whatever else this buyer can
  # spend at the shop, oldest first. A buyer who does not use it takes those off
  # as well. An order that prepaid money cannot pay for stays as it is. Returns
  # the order's row.
  def use!(db, order_id:, buyer_id: nil, use: true)
    order = Orders.lock_unpaid!(db, order_id)
    return order unless accepted?(order)

    by_code = use || buyer_id.nil? ? unclaimed_on(db, order_id) : []
    own = use ? usable(db, owner_id: buyer_id, **order.slice(:merchant_id, :currency)) : []
    Plan.write!(db, order, by_code + own)
  end

  # Puts one more unclaimed credit on an unpaid order, after those it has.
  # Returns the order's row.
  def add!(db, order_id:, credit_id:)
    order = Orders.lock_unpaid!(db, order_id)
    credit = find!(db, credit_id)
    check_fit!(order, [credit])
    raise NotFound, "prepaid credit #{credit_id} not found" if credit[:owner_id]

    Plan.write!(db, order, (unclaimed_on(db, order_id) + [credit]).uniq { it[:id] })
  end

  # A credit nobody has claimed yet becomes this buyer's. False when somebody was faster.
  def claim!(db, id:, owner_id:) = db[CREDITS].where(id:, owner_id: nil).exclude(status: "WAITING").update(owner_id:) == 1

  # The credits on an unpaid order that nobody has claimed: put there by their code.
  def unclaimed_on(db, order_id) = planned(db, { id: order_id }).select { it[:owner_id].nil? }

  # The same credits on the order that replaces an unpaid one. Returns the new order's row.
  def carry_over!(db, from:, to:)
    return to unless from && from[:prepaid_amount].positive?

    Plan.write!(db, to, planned(db, from))
  end

  # The credits on an unpaid order that still work, in the order they are used.
  def planned(db, order)
    ids = db[USES].where(order_id: order[:id]).order(:position).select_map(:credit_id)
    db[CREDITS].where(id: ids, status: "ACTIVE").as_hash(:id).values_at(*ids).compact
  end

  # Whether prepaid money can pay for an order at all. A capture later may be
  # for less, so those are left to cards.
  def accepted?(order) = order[:intent] == "CAPTURE" && order.values_at(:prepaid_kind, :subscription_charge_id).none?

  # Plans what these credits cover of an unpaid order, in this order, in place
  # of what it had. The caller has checked that the buyer may use them. None
  # takes them off. Returns the order's row.
  def put!(db, order_id:, credit_ids:)
    order = Orders.lock_unpaid!(db, order_id)
    credits = credit_ids.uniq.map { find!(db, it) }
    check_fit!(order, credits) if credits.any?
    Plan.write!(db, order, credits)
  end

  # Order id => [{credit_id:, kind:, amount:, returned:}] in the order they are used.
  def by_order(db, order_ids)
    return {} if order_ids.empty?

    db[USES.as(:u)].join(CREDITS.as(:c), id: :credit_id).where(Sequel[:u][:order_id] => order_ids).order(:position)
                   .select(Sequel[:u][:order_id], :credit_id, :kind, :amount, :returned).all.group_by { it[:order_id] }
                   .transform_values { |rows| rows.map { it.except(:order_id) } }
  end

  # The shop's account for it. It may go below zero only so that busy shops can
  # use balance shards; the credits are what holds the line.
  def account(db, merchant_id, currency)
    Ledger.account_for(db, owner_type: "merchant", owner_id: merchant_id, purpose: ACCOUNT, currency:, non_negative: false)
  end

  # --- For Payments and Disputes ----------------------------------------------

  def replan!(db, order) = Plan.replan!(db, order)
  def hold!(db, order) = Spending.new(db, order[:id]).hold!
  def release!(db, order) = Spending.new(db, order[:id]).release!
  # The held money is the shop's now. The caller posts it. Returns whose it was, or nil.
  def spend!(db, order) = Spending.new(db, order[:id]).spend!
  # A refund put amount back in the shop's account; this gives it to the credits.
  def give_back!(db, order_id, amount) = Spending.new(db, order_id).give_back!(amount)

  # The order that sold a credit was paid.
  def activate!(db, order) = Sale.new(db, order[:id]).activate!
  def sale(db, order_id) = Sale.new(db, order_id)

  def check_fit!(order, credits)
    raise InvalidRequest, "prepaid money cannot pay for this" unless accepted?(order)

    needed = [*order.values_at(:merchant_id, :currency), "ACTIVE"]
    fits = credits.all? { it.values_at(:merchant_id, :currency, :status) == needed }
    raise InvalidRequest, "a credit cannot be used for this order" unless fits
  end
  private_class_method :check_fit!
end
