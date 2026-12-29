# frozen_string_literal: true

require_relative "spec_helper"

RSpec.describe Jwallet::StripeBridge::Activities do
  let(:payment_intents) { instance_double(Stripe::PaymentIntentService) }
  let(:client) { instance_double(Stripe::StripeClient, v1: instance_double(Stripe::V1Services, payment_intents:)) }
  let(:attempt_id) { "0b6f0c3e-9d0c-4bb5-9a51-2f1f6e0f5a10" }
  let(:create_input) do
    { "attempt_id" => attempt_id, "order_id" => "ord-1", "kind" => "capture", "amount_minor" => 1000,
      "currency" => "USD", "capture_method" => "manual", "stripe_payment_method_id" => "pm_card_visa" }
  end

  describe Jwallet::StripeBridge::Activities::CreatePaymentIntent do
    subject(:activity) { described_class.new(client:) }

    it "creates and confirms with a key and metadata derived from the attempt" do
      allow(payment_intents).to receive(:create).and_return(payment_intent(status: "requires_capture"))

      result = activity.execute(create_input)
      expect(result).to include("id" => "pi_1", "status" => "requires_capture")
      expect(payment_intents).to have_received(:create).with(
        hash_including(amount: 1000, currency: "usd", capture_method: "manual", confirm: true,
                       payment_method: "pm_card_visa",
                       metadata: { jwallet_attempt_id: attempt_id, jwallet_order_id: "ord-1", jwallet_kind: "capture" }),
        { idempotency_key: "#{attempt_id}:create" }
      )
    end

    it "leaves out the order for a top-up" do
      allow(payment_intents).to receive(:create).and_return(payment_intent)
      activity.execute(create_input.merge("order_id" => nil, "kind" => "topup"))
      expect(payment_intents).to have_received(:create)
        .with(hash_including(metadata: { jwallet_attempt_id: attempt_id, jwallet_kind: "topup" }), anything)
    end

    it "says whether the buyer agrees to later payments, or is not there for this one" do
      sent = []
      allow(payment_intents).to receive(:create) do |params, _|
        sent << params.slice(:off_session, :setup_future_usage)
        payment_intent
      end
      ["SETUP", "RENEWAL", nil].each { activity.execute(create_input.merge("recurring" => it)) }
      expect(sent).to eq([{ setup_future_usage: "off_session" }, { off_session: true }, {}])
    end

    it "returns the declined PaymentIntent instead of failing" do
      declined = { id: "pi_2", object: "payment_intent", status: "requires_payment_method",
                   last_payment_error: { code: "card_declined", decline_code: "generic_decline" } }
      allow(payment_intents).to receive(:create).and_raise(
        stripe_error(Stripe::CardError, 402, { type: "card_error", code: "card_declined", payment_intent: declined })
      )

      result = activity.execute(create_input)
      expect(result).to include("id" => "pi_2", "status" => "requires_payment_method")
      expect(result.dig("last_payment_error", "decline_code")).to eq("generic_decline")
    end

    it "fails without retry when the card error carries no PaymentIntent" do
      allow(payment_intents).to receive(:create).and_raise(
        stripe_error(Stripe::CardError, 402, { type: "card_error", code: "card_declined" })
      )
      expect { activity.execute(create_input) }.to raise_error(Temporalio::Error::ApplicationError) { |e|
        expect(e.type).to eq("StripeCardError")
        expect(e.retryable?).to be(false)
        expect(e.details.first).to include("code" => "card_declined")
      }
    end
  end

  describe Jwallet::StripeBridge::Activities::Base do
    subject(:activity) { Jwallet::StripeBridge::Activities::RetrievePaymentIntent.new(client:) }

    {
      [Stripe::APIConnectionError, nil, {}] => ["StripeTransient", true],
      [Stripe::RateLimitError, 429, { type: "invalid_request_error", code: "rate_limit" }] => ["StripeTransient", true],
      [Stripe::APIError, 500, { type: "api_error" }] => ["StripeTransient", true],
      [Stripe::InvalidRequestError, 400, { type: "invalid_request_error", code: "lock_timeout" }] => ["StripeTransient", true],
      [Stripe::InvalidRequestError, 404, { type: "invalid_request_error", code: "resource_missing" }] =>
        ["StripeInvalidRequest", false],
      [Stripe::IdempotencyError, 400, { type: "idempotency_error" }] => ["StripeIdempotencyMismatch", false],
      [Stripe::AuthenticationError, 401, { type: "invalid_request_error" }] => ["StripeAuthentication", false],
      [Stripe::PermissionError, 403, { type: "invalid_request_error" }] => ["StripePermission", false]
    }.each do |(klass, status, error), (type, retryable)|
      it "maps #{klass.name.split('::').last} #{error[:code]} to #{type}" do
        allow(payment_intents).to receive(:retrieve).and_raise(stripe_error(klass, status, error))
        expect { activity.execute("payment_intent_id" => "pi_1") }
          .to raise_error(Temporalio::Error::ApplicationError) { |e|
            expect([e.type, e.retryable?]).to eq([type, retryable])
          }
      end
    end
  end

  describe Jwallet::StripeBridge::Activities::FindPaymentIntent do
    subject(:activity) { described_class.new(client:) }

    it "searches by the attempt id in metadata" do
      allow(payment_intents).to receive(:search)
        .and_return(Stripe::SearchResultObject.construct_from(object: "search_result", data: [payment_intent.to_hash]))
      expect(activity.execute("attempt_id" => attempt_id)).to include("id" => "pi_1")
      expect(payment_intents).to have_received(:search)
        .with({ query: "metadata['jwallet_attempt_id']:'#{attempt_id}'" }, {})
    end

    it "returns nil when Stripe has no match" do
      allow(payment_intents).to receive(:search)
        .and_return(Stripe::SearchResultObject.construct_from(object: "search_result", data: []))
      expect(activity.execute("attempt_id" => attempt_id)).to be_nil
    end

    it "refuses ids that could change the query" do
      expect { activity.execute("attempt_id" => "x' OR status:'succeeded") }.to raise_error(ArgumentError)
    end
  end

  it "captures and cancels with keys derived from the attempt" do
    allow(payment_intents).to receive_messages(capture: payment_intent, cancel: payment_intent(status: "canceled"))
    ids = { "attempt_id" => attempt_id, "payment_intent_id" => "pi_1" }

    described_class::CapturePaymentIntent.new(client:).execute(ids.merge("amount_minor" => 600))
    result = described_class::CancelPaymentIntent.new(client:).execute(ids.merge("reason" => "abandoned"))

    expect(result["status"]).to eq("canceled")
    expect(payment_intents).to have_received(:capture)
      .with("pi_1", { amount_to_capture: 600 }, { idempotency_key: "#{attempt_id}:capture" })
    expect(payment_intents).to have_received(:cancel)
      .with("pi_1", { cancellation_reason: "abandoned" }, { idempotency_key: "#{attempt_id}:cancel" })
  end

  it "lists every activity under a Stripe-prefixed name" do
    names = described_class::ALL.map { |k| Temporalio::Activity::Definition::Info.from_activity(k).name }
    expect(names).to all(start_with("Stripe"))
    expect(names.uniq.size).to eq(names.size)
  end

  it "refuses live keys" do
    expect { Jwallet::StripeBridge.client(api_key: "sk_live_123") }.to raise_error(ArgumentError, /sandbox/)
  end
end
