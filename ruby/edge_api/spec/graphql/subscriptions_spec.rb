# frozen_string_literal: true

require_relative "support"

RSpec.describe Subscriptions do
  include BuyerGraphqlHelpers

  let(:id) { "3b7f0a52-9d1c-4e6a-8f24-5c0d1e2f3a4b" }
  let(:plan) do
    v1::SubscriptionPlan.new(id: "plan-1", code: "k7m2xq9rtb", name: "Coffee pass", price: usd(2_500), period_unit: "MONTH",
                             period_count: 1, trial_days: 7, status: "ACTIVE")
  end

  def v1 = Jwallet::Core::V1
  def at(seconds) = Google::Protobuf::Timestamp.new(seconds:)

  def subscription(**)
    v1::Subscription.new(id:, plan:, merchant_name: "Kinfolk", buyer_id: BuyerGraphqlHelpers::BUYER_ID, status: "ACTIVE",
                         pay_with: "WALLET", period_end: at(1_801_209_600), created_at: at(1_798_531_200), **)
  end

  def charge(status)
    v1::SubscriptionCharge.new(id: "c-1", order_id: BuyerGraphqlHelpers::ORDER_ID, amount: usd(2_500), status:,
                               period_start: at(1_798_531_200), period_end: at(1_801_209_600))
  end

  # Runs one mutation and returns its payload.
  def change(name, input, fields: "subscription { id status } errors { code message }", **)
    run_graphql("mutation { #{name}(input: { #{input} }) { #{fields} } }", **).dig("data", name)
  end

  describe "Query.subscriptionOffer" do
    let(:query) do
      '{ subscriptionOffer(code: "k7m2xq9rtb") { plan { name periodUnit description } merchantName trial joinable
         dueToday { amountMinor } firstChargeAt subscriptionId } }'
    end

    it "shows anyone what joining means" do
      offer = v1::GetSubscriptionOfferResponse.new(plan:, merchant_name: "Kinfolk", joinable: true, trial: true,
                                                   due_today: usd(0), first_charge_at: at(1_799_136_000),
                                                   next_charge_at: at(1_799_136_000))
      allow(subscriptions_stub).to receive(:get_subscription_offer)
        .with(having_attributes(code: "k7m2xq9rtb", buyer_id: ""), anything).and_return(offer)
      expect(run_graphql(query, buyer_id: nil).dig("data", "subscriptionOffer")).to eq(
        "plan" => { "name" => "Coffee pass", "periodUnit" => "MONTH", "description" => nil }, "merchantName" => "Kinfolk",
        "trial" => true, "joinable" => true, "dueToday" => { "amountMinor" => "0" }, "firstChargeAt" => "2027-01-05T08:00:00Z",
        "subscriptionId" => nil
      )
    end

    it "is null for an address that does not exist" do
      allow(subscriptions_stub).to receive(:get_subscription_offer).and_raise(GRPC::NotFound)
      expect(run_graphql(query)).to eq("data" => { "subscriptionOffer" => nil })
    end
  end

  describe "joining" do
    let(:input) do
      'planId: "plan-1", payWith: CARD, savedPaymentMethodId: "card-1", dueTodayMinor: "2500", idempotencyKey: "k1"'
    end
    let(:fields) { "subscription { status } paymentAttempt { id } errors { code }" }

    it "starts the card payment core asks for" do
      attempt = attempt_proto(recurring: "SETUP")
      allow(subscriptions_stub).to receive(:start_subscription)
        .and_return(v1::StartSubscriptionResponse.new(subscription: subscription(status: "JOINING"), attempt:))
      expect(change("startSubscription", input, fields:)).to eq(
        "subscription" => { "status" => "JOINING" }, "errors" => [],
        "paymentAttempt" => { "id" => BuyerGraphqlHelpers::ATTEMPT_ID }
      )
      expect(workflows).to have_received(:start).with(attempt)
      expect(subscriptions_stub).to have_received(:start_subscription) do |request, **|
        expect(request.idempotency.to_h).to eq(actor: "buyer:#{BuyerGraphqlHelpers::BUYER_ID}", key: "k1")
        expect(request).to have_attributes(pay_with: "CARD", card_id: "card-1", due_today_minor: 2_500)
      end
    end

    it "asks for a retry when the payment could not be started, and says why when core says no" do
      allow(subscriptions_stub).to receive(:start_subscription)
        .and_return(v1::StartSubscriptionResponse.new(subscription:, attempt: attempt_proto))
      allow(workflows).to receive(:start).and_raise(Temporalio::Error::RPCError.new("down", code: 14, raw_grpc_status: nil))
      expect(change("startSubscription", input, fields:)["errors"]).to eq([{ "code" => "RETRY" }])

      { "subscription_already_joined" => "ALREADY_JOINED", "subscription_offer_changed" => "OFFER_CHANGED",
        "insufficient_funds" => "INSUFFICIENT_FUNDS", "subscription_card_unusable" => "CARD_DECLINED" }.each do |code, shown|
        allow(subscriptions_stub).to receive(:start_subscription).and_raise(refused(code, code))
        expect(change("startSubscription", input, fields:)["errors"]).to eq([{ "code" => shown }])
      end
    end

    it "needs a signed-in buyer" do
      result = run_graphql("mutation { startSubscription(input: { #{input} }) { errors { code } } }", buyer_id: nil)
      expect(result.dig("errors", 0, "extensions", "code")).to eq("UNAUTHENTICATED")
    end
  end

  it "ends, pauses and keeps, always as the buyer" do
    allow(subscriptions_stub).to receive(:change_subscription)
      .and_return(v1::ChangeSubscriptionResponse.new(subscription: subscription(ends: true)))
    { "CANCEL" => :SUBSCRIPTION_CHANGE_CANCEL, "KEEP" => :SUBSCRIPTION_CHANGE_KEEP }.each do |name, change|
      expect(change("changeSubscription", %(id: "#{id}", change: #{name}))).to include("errors" => [])
      expect(subscriptions_stub).to have_received(:change_subscription)
        .with(having_attributes(id:, buyer_id: BuyerGraphqlHelpers::BUYER_ID, merchant_id: "", change:), anything)
    end
    expect(change("changeSubscription",
                  %(id: "#{id}", change: PAUSE, months: 9))["errors"]).to match([include("code" => "INVALID")])
  end

  describe "using what the plan includes" do
    let(:fields) do
      "subscription { usesLeft moreAt plan { includes includesCount includesEvery } } use { number undone } errors { code }"
    end
    let(:coffee) { v1::SubscriptionPlan.new(**plan.to_h, includes: "coffee", includes_count: 1, includes_every: "DAY") }

    it "says how many are left, and the number the shop sees" do
      use = v1::SubscriptionUse.new(id: "u-1", number: "0412", used_at: at(1_798_531_200))
      allow(subscriptions_stub).to receive(:use_subscription).and_return(
        v1::UseSubscriptionResponse.new(subscription: subscription(plan: coffee, more_at: at(1_798_606_800)), use:)
      )
      expect(change("useSubscription", %(id: "#{id}", idempotencyKey: "tap"), fields:)).to eq(
        "subscription" => { "usesLeft" => 0, "moreAt" => "2026-12-30T05:00:00Z",
                            "plan" => { "includes" => "coffee", "includesCount" => 1, "includesEvery" => "DAY" } },
        "use" => { "number" => "0412", "undone" => false }, "errors" => []
      )
      expect(subscriptions_stub).to have_received(:use_subscription) do |request, **|
        expect(request).to have_attributes(id:, buyer_id: BuyerGraphqlHelpers::BUYER_ID, merchant_id: "")
        expect(request.idempotency.key).to eq("tap")
      end
    end

    it "says why not" do
      { "subscription_used_up" => "USED_UP", "subscription_payment_due" => "NOT_PAYABLE" }.each do |code, answer|
        allow(subscriptions_stub).to receive(:use_subscription).and_raise(grpc_error(GRPC::FailedPrecondition, "no", code))
        refused = change("useSubscription", %(id: "#{id}", idempotencyKey: "tap"), fields:)
        expect(refused["errors"]).to eq([{ "code" => answer }])
      end
      expect(change("useSubscription", %(id: "#{id}", idempotencyKey: ""), fields:)["errors"]).to eq([{ "code" => "INVALID" }])
    end
  end

  describe "moving to another plan" do
    let(:large) { v1::SubscriptionPlan.new(**plan.to_h, id: "plan-2", name: "Large pass", price: usd(5_000)) }

    it "shows what each would cost, and what is coming" do
      now = v1::SwitchNow.new(due_today: usd(3_250), credit: usd(1_750), next_charge_at: at(1_801_209_600))
      switches = [v1::SubscriptionSwitch.new(plan: large, now:, later_at: at(1_801_209_600)),
                  v1::SubscriptionSwitch.new(plan:, later_at: at(1_801_209_600))]
      paid = charge("PAID").tap { it.credit = usd(500) and it.plan_name = "Coffee pass" }
      allow(subscriptions_stub).to receive_messages(
        get_subscription: v1::GetSubscriptionResponse.new(subscription: subscription(next_plan: large), charges: [paid]),
        list_subscription_switches: v1::ListSubscriptionSwitchesResponse.new(switches:)
      )
      query = "{ subscription(id: \"#{id}\") { subscription { nextPlan { name } } payments { planName credit { amountMinor } }
               switches { plan { name } laterAt now { dueToday { amountMinor } credit { amountMinor } nextChargeAt } } } }"
      later = "2027-01-29T08:00:00Z"
      expect(run_graphql(query).dig("data", "subscription")).to eq(
        "subscription" => { "nextPlan" => { "name" => "Large pass" } },
        "payments" => [{ "planName" => "Coffee pass", "credit" => { "amountMinor" => "500" } }],
        "switches" => [{ "plan" => { "name" => "Large pass" }, "laterAt" => later,
                         "now" => { "dueToday" => { "amountMinor" => "3250" }, "credit" => { "amountMinor" => "1750" },
                                    "nextChargeAt" => later } },
                       { "plan" => { "name" => "Coffee pass" }, "laterAt" => later, "now" => nil }]
      )
      expect(subscriptions_stub).to have_received(:list_subscription_switches)
        .with(having_attributes(id:, buyer_id: BuyerGraphqlHelpers::BUYER_ID), anything)
    end

    it "moves as the buyer, with the amount they were shown, and starts the card payment" do
      attempt = attempt_proto
      allow(subscriptions_stub).to receive(:switch_subscription)
        .and_return(v1::SwitchSubscriptionResponse.new(subscription:, attempt:))
      input = %(id: "#{id}", planId: "plan-2", when: NOW, dueTodayMinor: "3250", idempotencyKey: "k3")
      fields = "paymentAttempt { id } errors { code }"
      expect(change("switchSubscription", input, fields:)).to eq("paymentAttempt" => { "id" => BuyerGraphqlHelpers::ATTEMPT_ID },
                                                                 "errors" => [])
      expect(workflows).to have_received(:start).with(attempt)
      expect(subscriptions_stub).to have_received(:switch_subscription)
        .with(having_attributes(id:, buyer_id: BuyerGraphqlHelpers::BUYER_ID, plan_id: "plan-2", when: "NOW",
                                due_today_minor: 3_250), anything)

      allow(subscriptions_stub).to receive(:switch_subscription)
        .and_raise(refused("subscription_offer_changed", "subscription_offer_changed"))
      expect(change("switchSubscription", input, fields:)["errors"]).to eq([{ "code" => "OFFER_CHANGED" }])
    end
  end

  it "changes what pays, and pays what is overdue" do
    allow(subscriptions_stub).to receive_messages(
      set_subscription_payment: v1::SetSubscriptionPaymentResponse.new(subscription:),
      pay_subscription: v1::PaySubscriptionResponse.new(subscription:)
    )
    expect(change("setSubscriptionPayment", %(id: "#{id}", payWith: WALLET))["errors"]).to eq([])
    expect(change("paySubscription", %(id: "#{id}", amountMinor: "2500", idempotencyKey: "k2"))["errors"]).to eq([])
    expect(workflows).not_to have_received(:start)
  end

  describe "a card payment the bank asks the buyer about" do
    let(:attempt) { attempt_proto(status: :CARD_PAYMENT_STATUS_REQUIRES_ACTION, client_secret: "pi_secret") }

    before do
      found = v1::GetSubscriptionResponse.new(subscription: subscription(status: "JOINING", payment_under_way: true),
                                              charges: [charge("OPEN")])
      allow(subscriptions_stub).to receive(:get_subscription).and_return(found)
      allow(card_payments_stub).to receive(:get_card_payment)
        .with(having_attributes(order_id: BuyerGraphqlHelpers::ORDER_ID), anything)
        .and_return(v1::GetCardPaymentResponse.new(attempt:))
    end

    it "can be finished from the subscription's page" do
      query = "{ subscription(id: \"#{id}\") { subscription { status } payments { paid at } paymentAttempt { clientSecret } } }"
      expect(run_graphql(query).dig("data", "subscription")).to eq(
        "subscription" => { "status" => "JOINING" }, "payments" => [{ "paid" => false, "at" => "2026-12-29T08:00:00Z" }],
        "paymentAttempt" => { "clientSecret" => "pi_secret" }
      )
    end

    it "can be given up" do
      expect(change("stopSubscriptionPayment", %(id: "#{id}"))["errors"]).to eq([])
      expect(workflows).to have_received(:signal).with(attempt, :cancel, { "reason" => "requested_by_customer" })
    end

    it "is left alone once it is with the bank" do
      attempt.status = :CARD_PAYMENT_STATUS_PENDING
      expect(change("stopSubscriptionPayment", %(id: "#{id}"))["errors"]).to eq([])
      expect(workflows).not_to have_received(:signal)
    end
  end

  it "lists the buyer's own, and finds nobody else's" do
    allow(subscriptions_stub).to receive(:list_buyer_subscriptions)
      .and_return(v1::ListBuyerSubscriptionsResponse.new(subscriptions: [subscription(status: "PAST_DUE", failure_code: "no",
                                                                                      next_try_at: at(1_798_617_600))]))
    result = run_graphql("{ viewer { subscriptions { merchantName status nextTryAt cardId stoppedBy } } }")
    expect(result.dig("data", "viewer", "subscriptions")).to eq(
      [{ "merchantName" => "Kinfolk", "status" => "PAST_DUE", "nextTryAt" => "2026-12-30T08:00:00Z", "cardId" => nil,
         "stoppedBy" => nil }]
    )
    allow(subscriptions_stub).to receive(:get_subscription).and_raise(GRPC::NotFound)
    expect(run_graphql("{ subscription(id: \"#{id}\") { payments { id } } }")).to eq("data" => { "subscription" => nil })
  end
end
