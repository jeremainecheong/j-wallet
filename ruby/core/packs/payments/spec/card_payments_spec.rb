# frozen_string_literal: true

require "json"

RSpec.describe Payments::CardPayments, :db do
  let(:merchant) { new_merchant(fee_bps: 290) }

  def start(order_id, key: SecureRandom.uuid, card: "pm_card_visa")
    described_class.start(db, actor: "spec", key:, order_id:, payment_method_id: card)
  end

  # A PaymentIntent as Stripe returns it (pi.to_hash), for an attempt.
  def intent(attempt, status, **extra)
    {
      "id" => "pi_#{attempt['attempt_id'].delete('-')[0, 24]}", "object" => "payment_intent",
      "amount" => attempt["amount_minor"], "currency" => attempt["currency"].downcase, "status" => status,
      "amount_capturable" => status == "requires_capture" ? attempt["amount_minor"] : 0,
      "amount_received" => status == "succeeded" ? attempt["amount_minor"] : 0,
      "capture_method" => attempt["capture_method"], "client_secret" => "pi_secret_#{attempt['attempt_id'][0, 8]}",
      "latest_charge" => "ch_#{attempt['attempt_id'][0, 8]}",
      "metadata" => { "jwallet_attempt_id" => attempt["attempt_id"], "jwallet_order_id" => attempt["order_id"] }
    }.merge(extra.transform_keys(&:to_s))
  end

  def apply(attempt, status, source: "api", **extra)
    described_class.apply_payment_intent(db, attempt_id: attempt["attempt_id"], payment_intent: intent(attempt, status, **extra),
                                             source:)
  end

  def card_payments(order_id) = db[Payments::TABLE].where(order_id:, method: "CARD").all

  def only(rows)
    expect(rows.size).to eq(1)
    rows.first
  end

  def order_status(order_id) = Orders.find!(db, order_id)[:status]
  def pending_of(merchant_id) = Funds.merchant_pending_balance(db, merchant_id, "USD")

  def outbox_types(order_id)
    db[Jwallet::Shared::Outbox::TABLE].where(partition_key: order_id).order(:created_at).select_map(:event_type)
  end

  describe "CAPTURE orders" do
    let(:order_id) { new_order(merchant, 4_000) }

    it "authorizes and captures at once, posting one balanced journal for gross, fee and merchant receivable" do
      stripe_pending = platform_balance("stripe_pending")
      fee_revenue = platform_balance("fee_revenue")
      attempt = start(order_id)
      expect(attempt).to include("status" => "PENDING", "capture_method" => "automatic", "amount_minor" => 4_000)
      expect(order_status(order_id)).to eq("APPROVED")

      captured = apply(attempt, "succeeded")

      expect(captured).to include("status" => "CAPTURED", "payment_intent_id" => intent(attempt, "succeeded")["id"])
      payment = only(card_payments(order_id))
      expect(payment).to include(amount: 4_000, fee: 116, status: "SUCCEEDED", payment_attempt_id: attempt["attempt_id"],
                                 stripe_charge_id: "ch_#{attempt['attempt_id'][0, 8]}", wallet_id: nil)
      expect(journal_sums([payment[:journal_id]])).to eq([0])
      expect(platform_balance("stripe_pending") - stripe_pending).to eq(-4_000)
      expect(pending_of(merchant)).to eq(3_884)
      expect(platform_balance("fee_revenue") - fee_revenue).to eq(116)
      expect(order_status(order_id)).to eq("COMPLETED")
      expect(outbox_types(order_id)).to include("payment.succeeded", "order.completed")
    end

    it "applies the same outcome from the API, a lookup and a webhook exactly once" do
      attempt = start(order_id)
      3.times { |i| apply(attempt, "succeeded", source: %w[api lookup webhook][i]) }

      expect(card_payments(order_id).size).to eq(1)
      expect(pending_of(merchant)).to eq(3_884)
    end

    it "records the PaymentIntent once even when the API response and the webhook race" do
      attempt = start(order_id)
      results = race(4) { |i| apply(attempt, "succeeded", source: i.even? ? "api" : "webhook") }

      expect(results).to all(include("status" => "CAPTURED"))
      expect(card_payments(order_id).size).to eq(1)
      expect(pending_of(merchant)).to eq(3_884)
    end

    it "replays a retried start and refuses a second attempt while one is live" do
      key = SecureRandom.uuid
      first = start(order_id, key:)
      expect(start(order_id, key:)).to eq(first)
      expect { start(order_id) }.to raise_error(Orders::NotPayable, /APPROVED/)
      wallet_id = new_wallet(balance: 9_999)
      expect { Payments.pay_with_wallet(db, actor: "spec", key: SecureRandom.uuid, order_id:, wallet_id:) }
        .to raise_error(Orders::NotPayable)
    end

    it "keeps 3-D Secure attempts open with the client secret for the browser" do
      attempt = apply(start(order_id), "requires_action")
      expect(attempt).to include("status" => "REQUIRES_ACTION", "client_secret" => start_with("pi_secret_"))
      expect(card_payments(order_id)).to be_empty
    end

    it "asks the buyer nothing when the webhook from before the charge arrives first" do
      attempt = apply(start(order_id), "requires_confirmation", source: "webhook")
      expect(attempt).to include("status" => "PENDING")
      expect(apply(attempt, "succeeded")).to include("status" => "CAPTURED")
    end

    it "treats a decline as final for the attempt and lets the buyer try another card" do
      attempt = start(order_id)
      declined = apply(attempt, "requires_payment_method",
                       last_payment_error: { "code" => "card_declined", "decline_code" => "insufficient_funds",
                                             "message" => "Your card has insufficient funds." })

      expect(declined).to include("status" => "DECLINED", "failure_code" => "insufficient_funds")
      expect(order_status(order_id)).to eq("CREATED")
      expect(apply(attempt, "succeeded")).to include("status" => "DECLINED") # an ended attempt never changes
      expect(card_payments(order_id)).to be_empty

      retry_attempt = start(order_id, card: "pm_card_mastercard")
      apply(retry_attempt, "succeeded")
      expect(only(card_payments(order_id))[:payment_attempt_id]).to eq(retry_attempt["attempt_id"])
    end

    it "keeps the order closed on a declined webhook, because Stripe can still charge that PaymentIntent" do
      attempt = apply(start(order_id), "requires_action")
      error = { "code" => "payment_intent_authentication_failure", "message" => "We could not authenticate your card." }

      expect(apply(attempt, "requires_payment_method", source: "webhook", last_payment_error: error))
        .to include("status" => "REQUIRES_ACTION", "failure_code" => "payment_intent_authentication_failure")
      expect { start(order_id) }.to raise_error(Orders::NotPayable)

      # The workflow has canceled it. Stripe may have dropped the error by then.
      expect(apply(attempt, "canceled", cancellation_reason: "abandoned"))
        .to include("status" => "DECLINED", "failure_code" => "payment_intent_authentication_failure",
                    "failure_message" => "We could not authenticate your card.")
      expect(order_status(order_id)).to eq("CREATED")
    end

    it "takes the payment when the buyer pays a declined PaymentIntent before it is canceled" do
      attempt = apply(start(order_id), "requires_action")
      apply(attempt, "requires_payment_method", source: "webhook", last_payment_error: { "code" => "card_declined" })

      expect(apply(attempt, "succeeded", source: "webhook")).to include("status" => "CAPTURED", "failure_code" => nil)
      expect(card_payments(order_id).size).to eq(1)
    end
  end

  it "does not start for an amount too small for Stripe to charge, and leaves the order payable" do
    small = new_order(new_merchant, 49)
    expect { start(small) }.to raise_error(Orders::NotPayable, /at least 50/)
    expect(Orders.find!(db, small)).to include(status: "CREATED")
  end

  describe "unknown outcomes" do
    let(:order_id) { new_order(merchant, 2_500) }

    it "never allows a new attempt while the first is unknown, and resolves it by lookup once" do
      attempt = start(order_id)
      expect(described_class.mark_unknown(db, attempt_id: attempt["attempt_id"],
                                              reason: "timeout")).to include("status" => "UNKNOWN")
      expect { start(order_id) }.to raise_error(Orders::NotPayable)

      apply(attempt, "succeeded", source: "lookup")
      apply(attempt, "succeeded", source: "webhook")

      expect(card_payments(order_id).size).to eq(1)
      expect(order_status(order_id)).to eq("COMPLETED")
    end

    it "ignores a lookup that has no news" do
      attempt = start(order_id)
      described_class.mark_unknown(db, attempt_id: attempt["attempt_id"], reason: "502")
      expect(apply(attempt, "processing", source: "lookup")).to include("status" => "UNKNOWN")
    end

    it "is a no-op once the attempt has ended" do
      attempt = start(order_id)
      apply(attempt, "succeeded")
      expect(described_class.mark_unknown(db, attempt_id: attempt["attempt_id"],
                                              reason: "late")).to include("status" => "CAPTURED")
    end
  end

  describe "AUTHORIZE orders" do
    let(:order_id) { new_order(merchant, 10_000, intent: "AUTHORIZE") }

    def authorize
      attempt = start(order_id)
      expect(attempt["capture_method"]).to eq("manual")
      apply(attempt, "requires_capture")
    end

    def capture_request(key: SecureRandom.uuid) = described_class.request_capture(db, actor: "spec", key:, order_id:)

    it "authorizes without touching the ledger, then captures on request" do
      attempt = authorize
      expect(attempt).to include("status" => "AUTHORIZED")
      expect(pending_of(merchant)).to eq(0)
      expect(outbox_types(order_id)).to include("payment.authorized")

      expect(capture_request).to include("status" => "CAPTURE_REQUESTED")
      expect(apply(attempt, "requires_capture", source: "webhook")).to include("status" => "CAPTURE_REQUESTED") # late webhook
      apply(attempt, "succeeded")

      expect(only(card_payments(order_id))).to include(amount: 10_000, fee: 290)
      expect(order_status(order_id)).to eq("COMPLETED")
    end

    it "records a partial capture at the captured amount" do
      attempt = authorize
      capture_request
      apply(attempt, "succeeded", amount_received: 6_000)

      expect(only(card_payments(order_id))).to include(amount: 6_000, fee: 174)
      expect(pending_of(merchant)).to eq(5_826)
    end

    it "refuses to capture an order that is not authorized" do
      start(order_id)
      expect { capture_request }.to raise_error(described_class::InvalidState, /no authorized/)
    end

    it "resumes a capture whose Stripe response was lost" do
      attempt = authorize
      capture_request
      described_class.mark_unknown(db, attempt_id: attempt["attempt_id"], reason: "timeout")

      expect(apply(attempt, "requires_capture", source: "lookup")).to include("status" => "CAPTURE_REQUESTED")
    end

    it "voids an authorization and the order" do
      attempt = authorize
      expect(described_class.request_void(db, actor: "spec", key: SecureRandom.uuid,
                                              order_id:)).to include("status" => "CANCEL_REQUESTED")

      expect(apply(attempt, "canceled", cancellation_reason: "requested_by_customer")).to include("status" => "CANCELED")
      expect(order_status(order_id)).to eq("VOIDED")
      expect(outbox_types(order_id)).to include("payment.voided", "order.voided")
      expect(card_payments(order_id)).to be_empty
    end

    it "reopens the order when Stripe cancels an authorization nobody asked to void (expiry)" do
      attempt = authorize
      apply(attempt, "canceled", cancellation_reason: "automatic")
      expect(order_status(order_id)).to eq("CREATED")
    end
  end

  it "rejects a PaymentIntent that belongs to another attempt" do
    order_id = new_order(merchant, 1_000)
    attempt = start(order_id)
    expect { apply(attempt, "succeeded", amount: 999) }.to raise_error(described_class::Mismatch, /amount/)
    expect { apply(attempt, "succeeded", metadata: { "jwallet_attempt_id" => SecureRandom.uuid }) }
      .to raise_error(described_class::Mismatch)
    apply(attempt, "requires_action")
    expect { apply(attempt, "succeeded", id: "pi_other") }.to raise_error(described_class::Mismatch, /pi_other/)
    expect(card_payments(order_id)).to be_empty
  end

  describe ".apply_stripe_event" do
    def store_event(type, object)
      id = "evt_#{SecureRandom.hex(8)}"
      payload = JSON.generate("id" => id, "type" => type, "data" => { "object" => object })
      db[described_class::STRIPE_EVENTS].insert(stripe_event_id: id, type:, object_id: object["id"],
                                                payload: Sequel.cast(payload, :jsonb))
      id
    end

    it "applies payment_intent events by attempt id and marks them applied" do
      order_id = new_order(merchant, 3_000)
      attempt = start(order_id)
      event_id = store_event("payment_intent.succeeded", intent(attempt, "succeeded"))

      expect(described_class.apply_stripe_event(db, stripe_event_id: event_id)).to include("status" => "CAPTURED")
      expect(described_class.apply_stripe_event(db, stripe_event_id: event_id)).to include("status" => "CAPTURED")
      expect(db[described_class::STRIPE_EVENTS].where(stripe_event_id: event_id).get(:applied_at)).not_to be_nil
      expect(card_payments(order_id).size).to eq(1)
      expect(described_class.card_payment_for_intent(db, intent(attempt, "succeeded")["id"]))
        .to include("order_id" => order_id, "merchant_id" => merchant, "amount_minor" => 3_000, "fee_minor" => 87)
    end

    it "leaves other events for their owners" do
      event_id = store_event("charge.dispute.created", { "id" => "dp_1" })
      expect(described_class.apply_stripe_event(db, stripe_event_id: event_id)).to be_nil
      expect(db[described_class::STRIPE_EVENTS].where(stripe_event_id: event_id).get(:applied_at)).to be_nil
    end
  end

  describe ".fail" do
    it "ends an attempt Stripe rejected before creating a PaymentIntent and frees the order" do
      order_id = new_order(merchant, 1_000)
      attempt = start(order_id, card: "pm_detached")
      failed = described_class.fail(db, attempt_id: attempt["attempt_id"], code: "resource_missing",
                                        message: "No such PaymentMethod")

      expect(failed).to include("status" => "FAILED", "failure_code" => "resource_missing")
      expect(order_status(order_id)).to eq("CREATED")
    end

    it "refuses once Stripe has a PaymentIntent for the attempt" do
      attempt = apply(start(new_order(merchant, 1_000)), "requires_action")
      expect { described_class.fail(db, attempt_id: attempt["attempt_id"], code: "x", message: "y") }
        .to raise_error(described_class::InvalidState)
    end
  end

  describe "settlements registered by other packs" do
    it "hands funding-plan attempts to their handler instead of posting a capture" do
      handler = Class.new do
        attr_reader :calls

        def initialize = @calls = []
        def captured(_db, attempt, capture) = @calls << [:captured, attempt[:id], capture[:amount_minor]]
        def failed(_db, attempt) = @calls << [:failed, attempt[:id]]
      end.new
      registered = described_class.settlement_for({ funding_plan_id: "any" })
      described_class.register_settlement("funding_plan", handler)
      order_id = new_order(merchant, 5_000)
      plan_id = SecureRandom.uuid
      db[Sequel[:orders][:funding_plans]].insert(id: plan_id, order_id:, buyer_id: SecureRandom.uuid, currency: "USD",
                                                 stripe_payment_method_id: "pm_card_visa", card_amount: 5_000)
      attempt_id = Jwallet::Shared::Db.transaction(db) do
        described_class.insert_attempt!(db, kind: "ORDER", order_id:, funding_plan_id: plan_id, amount: 2_000,
                                            currency: "USD", capture_method: "automatic",
                                            stripe_payment_method_id: "pm_card_visa")
      end

      apply(described_class.find(db, attempt_id), "succeeded")

      expect(handler.calls).to eq([[:captured, attempt_id, 2_000]])
      expect(card_payments(order_id)).to be_empty
    ensure
      described_class.register_settlement("funding_plan", registered)
    end
  end
end
