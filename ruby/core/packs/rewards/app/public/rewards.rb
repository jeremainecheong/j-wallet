# frozen_string_literal: true

# Rewards: a shop gives buyers something back for paying, however they pay,
# and pays for it itself. Two kinds:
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
# - A visit earns once per order, on the money paid for it: balance, card,
#   prepaid money. Buying prepaid money is not a visit; spending it is. What a
#   reward paid for earns nothing, so rewards never earn rewards.
# - Someone who pays without an account has CLAIM_DAYS to claim what they
#   earned. Until then the shop sets nothing aside.
# - Shares are rounded down, so splitting an order never earns more.
# - A stamp needs a least purchase, and a card can never be worth more than
#   what has to be spent to fill it.
# - A refund returns money first and the reward last, and never turns a reward
#   into money. It takes back what the refunded part had earned. When that has
#   been spent already, credit goes below zero and later rewards make it up;
#   the refund itself is never cut. A dispute does the same, until the shop
#   wins it.
# - Stamps and credit end a number of months after the last visit.
#
# Methods ending in ! run inside the caller's transaction. Locks follow core's
# order: ... wallets -> reward member (exclusive) -> ledger balances.
module Rewards
  PROGRAMS = Sequel[:rewards][:programs]
  MEMBERS = Sequel[:rewards][:members]
  VISITS = Sequel[:rewards][:visits]
  # An order's captured payments. The same as Payments::CAPTURED, which this pack may not name.
  CAPTURED = Sequel.lit("payments.payments@{FORCE_INDEX=payments_one_success_per_order_method,NO_FULL_SCAN}").freeze
  ACCOUNT = "rewards"
  CLAIM_DAYS = 30

  class InvalidRequest < StandardError; end
  # The buyer no longer has the reward they were shown.
  class Changed < StandardError; end
  # Claimed by someone else, too late, or nothing was earned.
  class NotClaimable < StandardError; end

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

  # What each of these buyers has waiting at a shop, by buyer id: {credit:, currency:, stamps:, expires_at:} and, under
  # stamps, {needed:, reward:}. Buyers with nothing are left out.
  def waiting(db, merchant_id:, buyer_ids:) = Standings.waiting(db, merchant_id, buyer_ids)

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

  # What paying an order earned and used, and where that leaves the buyer; nil
  # when the shop had no rewards then or nobody has claimed it.
  def earned(db, order_id:) = Standings.after_order(db, order_id)

  # The same with "merchant_name" and "program", for the buyer who paid. For
  # nil, what an order paid without an account has to claim. nil when it is not theirs.
  def earned_by(db, order_id:, buyer_id:)
    buyer_id ? Standings.after_order_of(db, order_id, buyer_id) : unclaimed(db, order_id:)
  end

  # What an order paid without an account earned, for its payer to claim:
  # {"merchant_name", "program", "earned", "stamps_earned", "claim_until"}, or nil.
  def unclaimed(db, order_id:) = Claims.new(db).preview(order_id)

  # Gives what such an order earned to a buyer, once. Repeating it changes
  # nothing. Whoever calls has checked that the caller is the one who paid.
  # Returns what earned_by does.
  def claim(db, order_id:, buyer_id:) = Claims.new(db).claim(order_id, buyer_id)

  # Keeps it for whoever signs in with this address: at once when the address
  # has an account, or else until then.
  def keep_for(db, order_id:, email:) = Claims.new(db).keep_for(order_id, email)

  # Gives a buyer who has just shown that the address is theirs everything
  # kept for it. Returns how many visits.
  def claim_kept(db, buyer_id:, email:) = Claims.new(db).claim_kept(buyer_id, email)

  # Ends stamps and credit whose time is up. Returns how many members.
  def expire(db, limit: 200) = Expiry.new(db).call(limit)

  # Opens the visit that paying a locked order makes, using `use` of the buyer's credit, or
  # what hold! has `held` for it. buyer_id is nil without an account. Returns a
  # Visit, or nil when the shop has no rewards.
  def visit!(db, order:, merchant:, buyer_id:, use: 0, held: 0)
    raise InvalidRequest, "a reward cannot be negative" if use.negative?
    raise InvalidRequest, "a reward cannot buy prepaid money" if order[:prepaid_kind] && (use + held).positive?
    return if order[:prepaid_kind]

    currency, prepaid = order.values_at(:currency, :prepaid_amount)

    program = Programs.active(db, merchant)
    program = nil unless program && program[:currency] == currency
    return if program.nil? && (use + held).zero?
    return UnclaimedVisit.new(db, merchant_id: merchant[:id], program:, prepaid:) unless buyer_id

    Visit.new(db, merchant_id: merchant[:id], program:, member: Members.lock!(db, merchant[:id], buyer_id, currency),
                  use:, held:, prepaid:)
  end

  # Sets part of the buyer's credit aside for a payment that takes a while.
  # It ends in visit! (held:) or release!.
  def hold!(db, merchant_id:, buyer_id:, currency:, amount:)
    Members.hold!(db, Members.lock!(db, merchant_id, buyer_id, currency), amount)
  end

  # Gives back what hold! took: the payment fell through.
  def release!(db, merchant_id:, buyer_id:, currency:, amount:)
    Members.release!(db, Members.lock!(db, merchant_id, buyer_id, currency), amount)
  end

  # Locks the visit behind an order whose money is about to go back. Returns a
  # Return, or nil when the order had nothing to do with rewards.
  def return!(db, order_id)
    payments = db.from(CAPTURED).where(order_id:, status: "SUCCEEDED").select_map(:id)
    # Found by payment and never by reading through the visits: others are being written.
    find = ->(**lock) { Jwallet::Shared::Bulk.find(db, VISITS, payments, key: :payment_id, **lock).values.first }
    visit = find.call or return
    # The member's lock covers their visits. One nobody has claimed is locked itself, and may be claimed by now.
    visit = find.call(mode: :update) unless visit[:member_id]
    member = visit[:member_id] && Members.lock_by_id!(db, visit[:member_id])
    Return.new(db, visit: find.call, member:)
  end

  # Where a shop's rewards money waits. It may go below zero only so that busy
  # shops can use balance shards; members' credit is what holds the line.
  def account(db, merchant_id, currency)
    Ledger.account_for(db, owner_type: "merchant", owner_id: merchant_id, purpose: ACCOUNT, currency:, non_negative: false)
  end
end
