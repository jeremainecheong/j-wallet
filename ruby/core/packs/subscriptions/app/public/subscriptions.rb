# frozen_string_literal: true

# Subscriptions: a shop sells something that renews by itself, such as a
# monthly coffee pass, and buyers pay for it from their balance or a card.
#
# The rules, in one place:
# - A plan's price never changes. Whoever joined keeps what they agreed to.
# - One period is one charge is one order, however often it is tried. A period
#   that nobody could charge for (we were down) is skipped, never billed late.
# - A refused renewal is tried again for a week (five days on weekly plans),
#   while the buyer keeps what they have. Then the subscription ends, and
#   nothing is owed. A card that will never work is not tried again.
# - Ending or pausing takes effect when the paid period is over. The buyer
#   needs one tap for it, and until then can take it back.
# - Nobody is charged by surprise: a free trial, a pause or a long period that
#   is about to end is announced three days ahead.
# - One free trial per buyer and shop.
# - A shop can end or pause a subscription, but only the buyer can start one,
#   restart one they paused, or change what pays for it.
# - A disputed payment ends the subscription.
# - A plan can include something, such as one coffee a day. What is not used is
#   not saved up, and nothing can be used while a payment is overdue.
# - A buyer can move to another plan the shop offers its members: at once, with
#   what they have not used taken off the price, or when the paid period is over.
#
# Time comes in as now:, so the demo and specs can tell the story of a year.
#
# Locks follow core's order, with the subscription after the order it pays:
#   payment attempt -> order -> subscription -> charge -> ... -> ledger balances
module Subscriptions
  PLANS = Sequel[:subscriptions][:plans]
  TABLE = Sequel[:subscriptions][:subscriptions]
  CHARGES = Sequel[:subscriptions][:charges]
  USES = Sequel[:subscriptions][:uses]
  EVENTS_TOPIC = "jwallet.payments.v1"
  METHODS = %w[WALLET CARD].freeze
  MAX_PAUSE_MONTHS = 3

  class NotFound < StandardError; end
  class InvalidRequest < StandardError; end

  # A "no" the buyer or shop can act on. code says which.
  class Refused < StandardError
    MESSAGES = {
      "plan_closed" => "nobody new can join this plan",
      "already_joined" => "the buyer is on this plan already",
      "offer_changed" => "what is due today differs from what the buyer was shown",
      "payment_under_way" => "a payment for this subscription is under way",
      "not_now" => "the subscription is not in a state that allows this",
      "not_theirs" => "only whoever stopped the subscription can restart it",
      "card_unusable" => "that card cannot be charged",
      "nothing_included" => "the plan includes nothing to use",
      "payment_due" => "a payment is overdue",
      "used_up" => "everything the plan includes has been used for now"
    }.freeze

    attr_reader :code

    def initialize(code)
      @code = code
      super(MESSAGES.fetch(code))
    end
  end

  module_function

  # Orders tells us how the orders we made ended. Called once at boot.
  def register!
    Orders.register_subscriptions(Outcomes)
  end

  # What /join/<code> shows: the plan and shop, whether this buyer can join,
  # what they get and pay today, and the subscription they already have.
  def offer(db, code:, buyer_id: nil) = Join.new(db, now: Time.now).offer(Plans.find_by_code!(db, code), buyer_id)

  # Joins a plan, once per idempotency key. due_today is what the buyer was
  # shown. Returns {"subscription_id", "attempt"}; attempt is the card payment
  # to run, nil when nothing is left to do.
  def join(db, now: Time.now, **) = Join.new(db, now:).call(**)

  def find!(db, id)
    row = db[TABLE].where(id:).first if Jwallet::Shared::Ids.uuid?(id)
    row or raise NotFound, "subscription #{id} not found"
  end

  # The same for one side of it. Anybody else's is reported as missing.
  def find_for!(db, id, **owner)
    row = find!(db, id)
    return row if owner.all? { |column, value| row[column] == value }

    raise NotFound, "subscription #{id} not found"
  end

  # A buyer's subscriptions, newest first; those that are over only for a while.
  def of_buyer(db, buyer_id)
    return [] unless Jwallet::Shared::Ids.uuid?(buyer_id)

    db[TABLE].where(buyer_id:).where(Sequel.lit("canceled_at IS NULL OR canceled_at > now() - INTERVAL '90 days'"))
             .where(Sequel.lit("cancel_reason IS DISTINCT FROM 'first_payment_failed'")).reverse(:created_at).limit(100).all
  end

  # A shop's subscribers, newest first. Returns [rows, has_more].
  def list(db, **) = Listing.new(db).page(**)

  # What each was charged for, newest first.
  def charges(db, id, limit: 24) = db[CHARGES].where(subscription_id: id).reverse(:number).limit(limit).all

  # Subscription id => the charge being collected.
  def open_charges(db, ids) = db[CHARGES].where(subscription_id: ids, status: "OPEN").as_hash(:subscription_id)

  # How subscriptions are doing at a shop. See Results.
  def results(db, merchant_id, now: Time.now) = Results.new(db, merchant_id, now:).call

  # by is "BUYER" or "SHOP". Each returns the row, and repeating one changes nothing more.
  def cancel(db, id:, by:, at_once: false, now: Time.now) = Changes.new(db, now:).cancel(id, by:, at_once:)
  def keep(db, id:, by:, now: Time.now) = Changes.new(db, now:).keep(id, by:)
  def pause(db, id:, by:, months: 0, now: Time.now) = Changes.new(db, now:).pause(id, by:, months:)
  def pay_with(db, id:, method:, card_id: nil, now: Time.now) = Changes.new(db, now:).pay_with(id, method:, card_id:)

  # The buyer pays now: what is overdue, or the first period after a pause.
  # Once per idempotency key. Returns the same as join.
  def pay(db, now: Time.now, **) = PayNow.new(db, now:).call(**)

  # Moving to another of the shop's plans. See Switch. at is "NOW" or "PERIOD_END".
  def switches(db, row, now: Time.now) = Switch.new(db, now:).options(row)
  def switch(db, now: Time.now, **) = Switch.new(db, now:).call(**)

  # What a plan includes. See Uses. by is "BUYER" or "SHOP"; uses are rows, newest first.
  def use(db, id:, by:, actor:, key:, now: Time.now) = Uses.new(db, now:).use(id, by:, actor:, key:)
  def undo_use(db, id:, merchant_id:, now: Time.now) = Uses.new(db, now:).undo(id, merchant_id:)
  def uses(db, id) = Uses.new(db, now: Time.now).of(id)
  def uses_today(db, merchant_id, now: Time.now) = Uses.new(db, now:).today(merchant_id)
  def uses_left(db, rows, plans, now: Time.now) = Uses.new(db, now:).left(rows, plans)

  # Does what is due. See Run.
  def run(db, now: Time.now, **) = Run.new(db, now:).call(**)
end
