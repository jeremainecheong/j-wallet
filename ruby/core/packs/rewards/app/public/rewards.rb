# frozen_string_literal: true

# Rewards: a shop gives buyers something back for paying from their jwallet
# balance, and pays for it itself. Two kinds:
#
#   STAMPS    every Nth visit is on the shop, up to an amount
#   CASHBACK  a share of what was paid, to spend at the same shop
#
# Both become credit at that shop. Credit is the shop's money, set aside in a
# ledger account of its own the moment it is earned, so a buyer can never hold
# a reward that nobody has paid for. For each shop, that account holds the sum
# of its members' credit (reconciliation checks it).
#
# The rules, in one place:
# - A visit earns on what was paid from the balance. What a reward paid for
#   earns nothing, so rewards never earn rewards.
# - Shares are rounded down, so splitting an order never earns more.
# - A stamp needs a least purchase, and a card can never be worth more than
#   what has to be spent to fill it.
# - A refund returns money first and the reward last, and never turns a reward
#   into money. It takes back what the refunded part had earned. When that has
#   been spent already, credit goes below zero and later rewards make it up;
#   the refund itself is never cut.
# - Stamps and credit end a number of months after the last visit.
#
# Methods ending in ! run inside the caller's transaction. Locks follow core's
# order: ... wallets -> reward member (exclusive) -> ledger balances.
module Rewards
  PROGRAMS = Sequel[:rewards][:programs]
  MEMBERS = Sequel[:rewards][:members]
  VISITS = Sequel[:rewards][:visits]
  ACCOUNT = "rewards"

  class InvalidRequest < StandardError; end
  # The buyer no longer has the reward they were shown.
  class Changed < StandardError; end

  module_function

  # The merchant's terms now, or nil when rewards are off.
  def program(db, merchant_id)
    Programs.active(db, Merchants.find!(db, merchant_id))
  end

  # Starts rewards or replaces the terms. Returns the program's row.
  def set_program(db, merchant_id:, actor:, terms:) = Programs.set(db, merchant_id:, actor:, terms:)

  # Nothing more is earned from now on; buyers keep what they have.
  def end_program(db, merchant_id:) = Programs.finish(db, merchant_id:)

  # How rewards are doing at a shop. See Results.
  def results(db, merchant_id) = Results.new(db, merchant_id).call

  # Where a buyer stands at each shop, latest visit first.
  def standings(db, buyer_id) = Standings.of_buyer(db, buyer_id)

  # What an order's shop offers this buyer (nil before sign-in): a standing
  # with "usable", or nil when there is nothing to earn or use.
  def for_order(db, order_id:, buyer_id: nil) = Standings.for_order(db, Orders.find!(db, order_id), buyer_id)

  # The same for a payment link, before there is an order.
  def for_link(db, code:, buyer_id: nil) = Standings.for_link(db, PaymentLinks.find_by_code!(db, code), buyer_id)

  # The same for any other purchase that has no order yet.
  def for_purchase(db, merchant_id:, amount:, currency:, buyer_id: nil)
    Standings.for_purchase(db, { merchant_id:, amount:, currency: }, buyer_id)
  end

  # Order id => {used:, earned:, stamps:} for the given orders that a reward
  # had a part in: what it covered and what the visit earned.
  def by_order(db, order_ids) = Standings.by_order(db, order_ids)

  # What paying an order earned, and where that leaves the buyer; nil when it
  # was not paid from a balance or the shop had no rewards then.
  def earned(db, order_id:) = Standings.after_order(db, order_id)

  # Ends stamps and credit whose time is up. Returns how many members.
  def expire(db, limit: 200) = Expiry.new(db).call(limit)

  # Opens the visit that a payment of amount makes, using `use` of the buyer's
  # credit. Returns a Visit, or nil when the shop has no rewards.
  def visit!(db, merchant:, buyer_id:, currency:, use:)
    raise InvalidRequest, "a reward cannot be negative" if use.negative?

    program = Programs.active(db, merchant)
    program = nil unless program && program[:currency] == currency
    return if program.nil? && use.zero?

    Visit.new(db, merchant_id: merchant[:id], program:, member: Members.lock!(db, merchant[:id], buyer_id, currency), use:)
  end

  # Locks the visit behind a payment that is about to be refunded. Returns a
  # Return, or nil when the payment had nothing to do with rewards.
  def return!(db, payment_id)
    visit = db[VISITS].where(payment_id:).first or return
    Return.new(db, visit:, member: Members.lock_by_id!(db, visit[:member_id]))
  end

  # Where a shop's rewards money waits. It may go below zero only so that busy
  # shops can use balance shards; members' credit is what holds the line.
  def account(db, merchant_id, currency)
    Ledger.account_for(db, owner_type: "merchant", owner_id: merchant_id, purpose: ACCOUNT, currency:, non_negative: false)
  end
end
