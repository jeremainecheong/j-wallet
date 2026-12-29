# frozen_string_literal: true

require "jwallet/core/subscriptions_service"

RSpec.describe Jwallet::Core::SubscriptionsService, :db do
  def v1 = Jwallet::Core::V1
  def idem = v1::IdempotencyContext.new(actor: "spec", key: SecureRandom.uuid)

  def code_of(...)
    ask(...)
    nil
  rescue GRPC::BadStatus => e
    e.metadata["error-code"]
  end

  subject(:service) { described_class.new(db:) }

  let(:merchant_id) { new_merchant }
  let(:buyer_id) { new_buyer }
  let(:plan) do
    ask(:create_subscription_plan, idempotency: idem, merchant_id:, name: "Coffee pass", description: "One a day",
                                   price: v1::Money.new(amount_minor: 2_500, currency: "USD"), period_unit: "MONTH").plan
  end

  before { new_wallet(balance: 10_000, owner_id: buyer_id) }

  def new_buyer
    SecureRandom.uuid.tap { |id| db[BuyerAccounts::ACCOUNTS].insert(buyer_id: id, email: "#{id}@example.com", stripe_customer_id: "cus_#{id}") }
  end

  def ask(name, **fields)
    message = name.to_s.split("_").map(&:capitalize).join
    service.public_send(name, v1.const_get("#{message}Request").new(**fields), nil)
  end

  def joining = { idempotency: idem, plan_id: plan.id, buyer_id:, pay_with: "WALLET", due_today_minor: 2_500 }

  def start(**changes)
    ask(:start_subscription, **joining, **changes)
  end

  it "sells a plan, shows both sides the same subscription and reports how it is doing" do
    expect(plan).to have_attributes(name: "Coffee pass", period_unit: "MONTH", period_count: 1, status: "ACTIVE", active: 0)
    offer = ask(:get_subscription_offer, code: plan.code, buyer_id:)
    expect(offer).to have_attributes(joinable: true, trial: false, merchant_name: "Spec Shop", subscription_id: "")
    expect(offer.due_today.amount_minor).to eq(2_500)

    started = start
    expect(started.attempt).to be_nil
    expect(started.subscription).to have_attributes(status: "ACTIVE", buyer_email: "#{buyer_id}@example.com",
                                                    payment_under_way: false)
    expect(ask(:get_subscription_offer, code: plan.code, buyer_id:).subscription_id).to eq(started.subscription.id)

    mine = ask(:list_buyer_subscriptions, buyer_id:).subscriptions
    theirs = ask(:list_subscriptions, merchant_id:, status: "ACTIVE", plan_id: plan.id).subscriptions
    expect(mine).to eq(theirs)
    expect(ask(:get_subscription, id: mine.first.id, buyer_id:).charges).to match([have_attributes(status: "PAID", tries: 1)])
    results = ask(:get_subscription_results, merchant_id:)
    expect(results).to have_attributes(active: 1, joined: 1, left: 0, monthly: have_attributes(amount_minor: 2_500))
    expect(results.weeks.last).to have_attributes(taken_minor: 2_500, payments: 1)
    expect(ask(:list_subscription_plans, merchant_id:).plans.map(&:active)).to eq([1])
  end

  it "lets each side stop it, and only its own side see it" do
    id = start.subscription.id
    expect(ask(:change_subscription, id:, buyer_id:, change: :SUBSCRIPTION_CHANGE_PAUSE,
                                     months: 1).subscription).to have_attributes(pauses: true)
    expect(code_of(:change_subscription, id:, merchant_id:, change: :SUBSCRIPTION_CHANGE_KEEP)).to eq("subscription_not_theirs")
    expect(ask(:change_subscription, id:, buyer_id:,
                                     change: :SUBSCRIPTION_CHANGE_KEEP).subscription).to have_attributes(pauses: false)
    expect(code_of(:change_subscription, id:, buyer_id:, change: :SUBSCRIPTION_CHANGE_CANCEL_NOW)).to eq("parameter_invalid")
    ended = ask(:change_subscription, id:, merchant_id:, change: :SUBSCRIPTION_CHANGE_CANCEL_NOW).subscription
    expect(ended).to have_attributes(status: "CANCELED", stopped_by: "SHOP")

    expect(code_of(:get_subscription, id:, buyer_id: new_buyer)).to eq("resource_missing")
    expect(code_of(:get_subscription, id:, merchant_id: new_merchant)).to eq("resource_missing")
    expect(code_of(:get_subscription, id:)).to eq("parameter_invalid")
  end

  it "hands the caller the card payment to run" do
    card = SavedPaymentMethods.record(db, buyer_id:, stripe_payment_method_id: "pm_#{SecureRandom.hex(8)}", brand: "visa",
                                          last4: "4242", exp_month: 12, exp_year: 2040)["id"]
    started = start(pay_with: "CARD", card_id: card)
    expect(started.subscription).to have_attributes(status: "JOINING", payment_under_way: true)
    expect(started.attempt).to have_attributes(recurring: "SETUP", stripe_customer_id: "cus_#{buyer_id}", kind: "ORDER")
  end

  it "says why not" do
    refused = ->(**changes) { code_of(:start_subscription, **joining, **changes) }
    expect(refused.call(due_today_minor: 1)).to eq("subscription_offer_changed")
    expect(refused.call(plan_id: SecureRandom.uuid)).to eq("resource_missing")
    expect(refused.call(pay_with: "CASH")).to eq("parameter_invalid")
    expect(refused.call(buyer_id: new_buyer)).to eq("insufficient_funds")
    ask(:update_subscription_plan, merchant_id:, id: plan.id, status: "CLOSED")
    expect(refused.call).to eq("subscription_plan_closed")
    price = v1::Money.new(amount_minor: 500, currency: "USD")
    expect(code_of(:create_subscription_plan, idempotency: idem, merchant_id:, name: " ", price:, period_unit: "MONTH"))
      .to eq("parameter_invalid")
  end

  it "runs one lane of what is due" do
    start
    db[Subscriptions::TABLE].exclude(merchant_id:).exclude(due_at: nil).update(due_at: Time.utc(2100))
    db[Subscriptions::TABLE].where(merchant_id:).update(due_at: Time.now, period_end: Time.now)
    answers = [0, 1].map { ask(:run_subscriptions, lane: it, lanes: 2) }
    expect(answers.sum(&:due)).to eq(1)
    expect(ask(:run_subscriptions).due).to eq(0)
    expect(code_of(:run_subscriptions, lane: 2, lanes: 2)).to eq("parameter_invalid")
  end

  describe "a plan that includes something" do
    let(:plan) do
      ask(:create_subscription_plan, idempotency: idem, merchant_id:, name: "Coffee pass", includes: "coffee", includes_count: 1,
                                     includes_every: "DAY", period_unit: "MONTH",
                                     price: v1::Money.new(amount_minor: 2_500, currency: "USD")).plan
    end

    it "is used once, seen by both sides, and taken back by the shop" do
      expect(plan).to have_attributes(includes: "coffee", includes_count: 1, includes_every: "DAY")
      id = start.subscription.id
      used = ask(:use_subscription, idempotency: idem, id:, buyer_id:)
      expect(used.subscription).to have_attributes(uses_left: 0, more_at: be_truthy)
      expect(used.use).to have_attributes(plan_name: "Coffee pass", includes: "coffee", used_by: "BUYER", number: /\A\d{4}\z/)
      expect(code_of(:use_subscription, idempotency: idem, id:, merchant_id:)).to eq("subscription_used_up")

      expect(ask(:list_subscription_uses, merchant_id:)).to have_attributes(uses: [used.use], offered: true)
      expect(ask(:get_subscription, id:, buyer_id:).uses).to eq([used.use])
      expect(ask(:get_subscription_results, merchant_id:).used).to eq(1)

      expect(code_of(:undo_subscription_use, merchant_id: new_merchant, id: used.use.id)).to eq("resource_missing")
      expect(ask(:undo_subscription_use, merchant_id:, id: used.use.id).use.undone_at).to be_truthy
      again = ask(:use_subscription, idempotency: idem, id:, merchant_id:)
      expect(again.use.used_by).to eq("SHOP")
    end

    it "belongs to one buyer and one shop" do
      id = start.subscription.id
      expect(code_of(:use_subscription, idempotency: idem, id:, buyer_id: new_buyer)).to eq("resource_missing")
      expect(code_of(:use_subscription, idempotency: idem, id:, merchant_id: new_merchant)).to eq("resource_missing")
      expect(ask(:list_subscription_uses, merchant_id: new_merchant)).to have_attributes(uses: [], offered: false)
    end
  end
end
