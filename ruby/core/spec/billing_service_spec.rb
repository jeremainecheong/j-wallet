# frozen_string_literal: true

require "jwallet/core/billing_service"
require "jwallet/core/merchants_service"
require "jwallet/core/webhooks_service"

RSpec.describe Jwallet::Core::BillingService, :db do
  subject(:service) { described_class.new(db:) }

  let(:v1) { Jwallet::Core::V1 }
  let(:merchant_id) { new_merchant(fee_bps: 290) }

  def subscribe(plan)
    snapshot = { id: "sub_#{merchant_id}", customer: "cus_#{merchant_id}", account_id: merchant_id, status: "active",
                 cancel_at_period_end: false, price_lookup_key: "jwallet_#{plan}_v1", current_period_start: Time.now.to_i - 60,
                 current_period_end: Time.now.to_i + 86_400 }
    service.get_billing(v1::GetBillingRequest.new(merchant_id:), nil)
    service.apply_subscription_snapshot(
      v1::ApplySubscriptionSnapshotRequest.new(snapshot_json: JSON.generate(snapshot), observed_at: Time.now.utc.iso8601(6)), nil
    )
  end

  it "lists plans with prices, rates and limits" do
    growth = service.list_plans(v1::ListPlansRequest.new, nil).plans.find { it.code == "growth" }
    expect(growth.to_h).to include(name: "Growth", monthly_price: { amount_minor: 4_900, currency: "USD" },
                                   included_payments: 5_000)
    expect(growth.limits["webhook_endpoints"]).to eq(10)
  end

  it "shows a merchant's plan, usage and limits, before and after subscribing" do
    billing = service.get_billing(v1::GetBillingRequest.new(merchant_id:), nil)
    expect(billing.plan.code).to eq("starter")
    expect(billing.usage.has_included_payments?).to be(false)
    expect(billing.limits.find { it.name == "webhook_endpoints" }).to have_attributes(maximum: 5, used: 0)

    expect(subscribe("growth")).to have_attributes(account_id: merchant_id, plan: "growth", subscription_status: "ACTIVE")
    billing = service.get_billing(v1::GetBillingRequest.new(merchant_id:), nil)
    expect(billing).to have_attributes(status: "active", has_customer: true, card: nil)
    expect(billing.usage).to have_attributes(payments: 0, included_payments: 5_000)
  end

  it "answers with an empty state for a subscription that is not ours" do
    request = v1::ApplySubscriptionSnapshotRequest.new(snapshot_json: '{"id":"sub_x","status":"active"}',
                                                       observed_at: Time.now.utc.iso8601)
    expect(service.apply_subscription_snapshot(request, nil).account_id).to eq("")
  end

  it "stops a webhook endpoint or API key over the plan's limit with plan_limit_reached" do
    webhooks = Jwallet::Core::WebhooksService.new(db:)
    create = lambda do |n|
      webhooks.create_webhook_endpoint(
        v1::CreateWebhookEndpointRequest.new(idempotency: v1::IdempotencyContext.new(actor: "spec", key: SecureRandom.uuid),
                                             merchant_id:, url: "https://example.com/#{n}"), nil
      )
    end
    5.times(&create)
    expect { create.call(6) }.to raise_error(GRPC::FailedPrecondition, /Starter plan includes up to 5 webhook endpoints/) { |e|
      expect(e.metadata["error-code"]).to eq("plan_limit_reached")
    }

    merchants = Jwallet::Core::MerchantsService.new(db:)
    5.times { merchants.create_api_key(v1::CreateApiKeyRequest.new(merchant_id:), nil) }
    expect { merchants.create_api_key(v1::CreateApiKeyRequest.new(merchant_id:), nil) }
      .to raise_error(GRPC::FailedPrecondition, /api keys/)
  end

  it "sets and clears a merchant's own rates" do
    rates = v1::Rates.new(card_fee_bps: 250, card_fee_fixed: 10, wallet_fee_bps: 50, wallet_fee_fixed: 0)
    set = service.set_merchant_rates(v1::SetMerchantRatesRequest.new(actor: "ops:ana", merchant_id:, rates:, reason: "deal"), nil)
    expect(set).to have_attributes(card_fee_bps: 250, wallet_fee_fixed: 0)
    cleared = service.set_merchant_rates(v1::SetMerchantRatesRequest.new(actor: "ops:ana", merchant_id:, reason: "over"), nil)
    expect(cleared.card_fee_bps).to eq(340)
  end

  it "keeps the Stripe customer once recorded" do
    service.get_billing(v1::GetBillingRequest.new(merchant_id:), nil)
    record = lambda { |id|
      service.record_billing_customer(v1::RecordBillingCustomerRequest.new(account_id: merchant_id, stripe_customer_id: id), nil)
    }
    expect(record.call("cus_a#{merchant_id}").stripe_customer_id).to eq("cus_a#{merchant_id}")
    expect { record.call("cus_b") }.to raise_error(GRPC::FailedPrecondition, /already has/)
  end
end
