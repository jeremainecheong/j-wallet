# frozen_string_literal: true

require "net/http"
require_relative "spec_helper"

RSpec.describe Jwallet::StripeBridge::Activities::Billing do
  let(:subscription) do
    { "id" => "sub_1", "customer" => "cus_1", "status" => "active", "cancel_at_period_end" => false,
      "metadata" => { "jwallet_account_id" => "a1" }, "default_payment_method" => nil,
      "items" => { "data" => [{ "price" => { "lookup_key" => "jwallet_growth_v1" }, "current_period_start" => 1,
                                "current_period_end" => 2 }] } }
  end

  it "reads the card from the subscription, or else from the customer" do
    customer = { "id" => "cus_1", "invoice_settings" => { "default_payment_method" => { "card" => { "last4" => "4444" } } } }
    expect(described_class.subscription_snapshot(subscription)["card"]).to be_nil
    expect(described_class.subscription_snapshot(subscription.merge("customer" => customer)))
      .to include("customer" => "cus_1", "account_id" => "a1", "price_lookup_key" => "jwallet_growth_v1",
                  "card" => { "last4" => "4444" })
  end

  it "counts only what was paid through Stripe as charged" do
    payment = lambda { |type, amount, status = "paid"|
      { "status" => status, "amount_paid" => amount, "payment" => { "type" => type, type => "#{type}_1" } }
    }
    invoice = { "id" => "in_1", "customer" => "cus_1", "status" => "paid", "currency" => "usd", "created" => 1,
                "amount_due" => 900, "amount_paid" => 900, "lines" => { "data" => [{ "description" => "Growth" }] },
                "payments" => { "data" => [payment.call("payment_intent", 600), payment.call("out_of_band_payment", 300),
                                           payment.call("payment_intent", 0, "canceled")] } }
    expect(described_class.invoice_snapshot(invoice))
      .to include("amount_charged" => 600, "payment_intent_id" => "payment_intent_1", "description" => "Growth",
                  "next_attempt_at" => nil)
  end

  describe "the activities, against the Stripe fake", :stripe_fake do
    let(:account_id) { SecureRandom.uuid }
    let(:client) { Jwallet::StripeBridge.client(api_base: ENV.fetch("STRIPE_FAKE_URL")) }
    let(:prices) { { "growth" => price("growth", 4_900), "scale" => price("scale", 24_900) } }
    let(:customer_id) do
      run(:CreateBillingCustomer, account_id:, name: "Corner Bakery", email: nil).fetch("customer_id")
    end

    def run(name, **input)
      Jwallet::StripeBridge::Activities.const_get(name).new(client:).execute(input.transform_keys(&:to_s))
    end

    def fake(path, body = {})
      uri = URI("#{ENV.fetch('STRIPE_FAKE_URL')}/_fake/#{path}")
      JSON.parse(Net::HTTP.post(uri, JSON.generate(body), "Content-Type" => "application/json").tap(&:value).body)
    end

    def price(code, monthly_price)
      run(:EnsurePlanPrice, lookup_key: "jwallet_#{code}_v1", name: code.capitalize, monthly_price:, currency: "USD")
        .fetch("price_id")
    end

    def checkout(plan)
      run(:CreateCheckoutSession, account_id:, customer_id:, price_id: prices.fetch(plan),
                                  success_url: "http://shop.test/ok", cancel_url: "http://shop.test/no",
                                  idempotency_key: SecureRandom.uuid)
    end

    def subscribe(plan) = fake("checkout/#{checkout(plan).fetch('id')}/complete").fetch("subscription")

    def change(subscription_id, change, **input)
      run(:UpdateSubscription, subscription_id:, change:, idempotency_key: SecureRandom.uuid, **input)
    end

    def read(subscription_id) = run(:RetrieveSubscription, subscription_id:)

    it "publishes a price once and refuses one that costs something else" do
      expect(price("growth", 4_900)).to eq(prices["growth"])
      expect { price("growth", 5_000) }.to raise_error(Temporalio::Error::ApplicationError, /not 5000/)
    end

    it "subscribes through Checkout, upgrades, schedules a downgrade and undoes it for the next upgrade" do
      subscription_id = subscribe("growth")
      expect(read(subscription_id)["snapshot"])
        .to include("account_id" => account_id, "customer" => customer_id, "status" => "active",
                    "price_lookup_key" => "jwallet_growth_v1", "card" => include("brand" => "visa", "last4" => "4242"))

      upgraded = change(subscription_id, "upgrade", price_id: prices["scale"])
      expect(upgraded["snapshot"]).to include("price_lookup_key" => "jwallet_scale_v1")
      invoice = run(:RetrieveInvoice, invoice_id: upgraded["invoice_id"])["snapshot"]
      expect(invoice).to include("status" => "paid", "amount_charged" => be_within(2).of(20_000),
                                 "payment_intent_id" => start_with("pi_"), "hosted_url" => include("/invoice/"))

      later = change(subscription_id, "downgrade", price_id: prices["growth"])
      expect(later["invoice_id"]).to eq(upgraded["invoice_id"])
      again = change(subscription_id, "upgrade", price_id: prices["scale"], current_price_id: prices["scale"])
      expect(again["invoice_id"]).to eq(upgraded["invoice_id"]) # already paid for
      expect(change(subscription_id, "cancel")["snapshot"]["cancel_at_period_end"]).to be(true)
      expect(change(subscription_id, "resume", price_id: prices["scale"])["snapshot"]["cancel_at_period_end"]).to be(false)
    end

    it "leaves the subscription alone when the card is refused" do
      subscription_id = subscribe("growth")
      portal = run(:CreatePortalSession, customer_id:, return_url: "http://shop.test")["url"]
      fake("portal/#{portal.split('/').last}/card", payment_method: "pm_card_chargeCustomerFail")
      expect { change(subscription_id, "upgrade", price_id: prices["scale"]) }
        .to raise_error(Temporalio::Error::ApplicationError) { expect(it.type).to eq("StripeCardError") }
      expect(read(subscription_id)["snapshot"]).to include("price_lookup_key" => "jwallet_growth_v1", "status" => "active")
    end

    it "closes a session, and says when it was already paid" do
      open = checkout("growth")
      expect(run(:CloseCheckoutSession, checkout_session_id: open["id"])).to include("status" => "expired")
      expect(run(:CloseCheckoutSession, checkout_session_id: open["id"])).to include("status" => "expired")
      paid = checkout("growth")
      fake("checkout/#{paid['id']}/complete")
      expect(run(:CloseCheckoutSession, checkout_session_id: paid["id"]))
        .to include("status" => "complete", "subscription_id" => start_with("sub_"))
    end

    it "bills overage once: on the open draft, later when there is none, alone when the subscription ended" do
      subscription_id = subscribe("growth")
      usage = { stripe_customer_id: customer_id, amount: 250, currency: "USD", description: "Extra payments" }
      fake("clock/advance", days: 31)
      draft = read(subscription_id)["draft_invoice_id"]
      period_id = SecureRandom.uuid
      bill = -> { run(:BillUsage, period_id:, draft_invoice_id: draft, subscription_live: true, **usage) }
      items = Array.new(2) { bill.call }
      expect(items.uniq.size).to eq(1)
      fake("clock/advance", seconds: 3_600)
      expect(run(:RetrieveInvoice, invoice_id: draft)["snapshot"]).to include("amount_charged" => 5_150)

      # The draft has gone out by now, so this waits for the next invoice.
      waiting = run(:BillUsage, period_id: SecureRandom.uuid, draft_invoice_id: draft, subscription_live: true, **usage)
      expect(client.v1.invoice_items.retrieve(waiting["invoice_item_id"]).invoice).to be_nil

      final = SecureRandom.uuid
      2.times { run(:BillUsage, period_id: final, draft_invoice_id: nil, subscription_live: false, **usage) }
      alone = client.v1.invoices.list({ customer: customer_id }).data.first
      expect([alone.billing_reason, alone.amount_due]).to eq(["manual", 500])
    end
  end
end
