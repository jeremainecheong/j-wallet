# frozen_string_literal: true

RSpec.describe Refunds, :db do
  let(:merchant) { new_merchant(fee_bps: 290) }
  let(:buyer) { new_wallet(balance: 10_000) }

  def paid(amount, wallet_id = buyer)
    Payments.pay_with_wallet(db, actor: "spec", key: SecureRandom.uuid, order_id: new_order(merchant, amount),
                                 wallet_id:).fetch("payment_id")
  end

  def refund(payment_id, amount = nil, key: SecureRandom.uuid, reason: "")
    described_class.create(db, actor: "spec", key:, payment_id:, amount: amount && usd(amount), reason:)
  end

  def pending_balance = Funds.merchant_pending_balance(db, merchant, "USD")

  describe ".create for a wallet payment" do
    it "returns the money to the buyer's wallet from the merchant, in its own balanced journal" do
      payment_id = paid(4_000)
      fee_revenue = platform_balance("fee_revenue")

      result = refund(payment_id, 1_500, reason: "damaged")

      expect(result).to include("payment_id" => payment_id, "amount_minor" => 1_500, "status" => "SUCCEEDED",
                                "reason" => "damaged")
      expect(balance_of(buyer)).to eq(7_500)
      expect(pending_balance).to eq(3_884 - 1_500)
      expect(platform_balance("fee_revenue")).to eq(fee_revenue)
      expect(journal_sums([result["journal_id"]])).to eq([0])
      expect(db[Ledger::JOURNALS].where(id: result["journal_id"]).get(:reference_id)).to eq(result["id"])
      expect(Payments.find!(db, payment_id)).to include(status: "SUCCEEDED")
    end

    it "does not wait for refunds of other orders" do
      mine, other = Array.new(2) { paid(1_000) }
      locked, done = Array.new(2) { Queue.new }
      holder = Thread.new do
        db.transaction do
          Payments.lock_for_refund!(db, other)
          locked << true
          done.pop(timeout: 10)
        end
      end
      locked.pop
      refunding = Thread.new { refund(mine) }
      expect(refunding.join(5)&.value).to include("status" => "SUCCEEDED")
    ensure
      done << true
      [holder, refunding].compact.each(&:join)
    end

    it "allows partial refunds until nothing remains, and refunds the rest when no amount is given" do
      payment_id = paid(8_000)
      refund(payment_id, 5_000)
      expect(described_class.remaining(db, Payments.find!(db, payment_id))).to eq(3_000)

      expect(refund(payment_id)).to include("amount_minor" => 3_000)
      expect(balance_of(buyer)).to eq(10_000)
      expect { refund(payment_id, 1) }.to raise_error(Refunds::NotRefundable, /fully refunded/)
      expect(described_class.for_payment(db, payment_id).map { |r| r["amount_minor"] }).to eq([5_000, 3_000])
    end

    it "rejects a refund larger than what remains and records nothing" do
      payment_id = paid(8_000)
      refund(payment_id, 5_000)
      journals = db[Ledger::JOURNALS].count

      expect { refund(payment_id, 5_000) }.to raise_error(Refunds::NotRefundable, /exceeds the 3000 remaining/)
      expect(db[Ledger::JOURNALS].count).to eq(journals)
      expect(balance_of(buyer)).to eq(7_000)
    end

    it "gives a refused request the same answer every time" do
      payment_id = paid(1_000)
      key = SecureRandom.uuid
      2.times do
        expect { refund(payment_id, 2_000, key:) }.to raise_error(Refunds::NotRefundable, /exceeds the 1000 remaining/)
      end
      expect(refund(payment_id, 1_000)).to include("status" => "SUCCEEDED")
    end

    it "replays a retried request instead of refunding twice, and rejects the key with other parameters" do
      payment_id = paid(1_000)
      key = SecureRandom.uuid
      first = refund(payment_id, 400, key:)
      expect(refund(payment_id, 400, key:)).to eq(first)
      expect(balance_of(buyer)).to eq(9_400)
      expect { refund(payment_id, 500, key:) }.to raise_error(Idempotency::KeyReused)
    end

    it "validates the amount, currency, reason and payment" do
      payment_id = paid(1_000)
      expect { refund(payment_id, 0) }.to raise_error(Refunds::InvalidRequest, /positive/)
      expect do
        described_class.create(db, actor: "spec", key: SecureRandom.uuid, payment_id:,
                                   amount: Jwallet::Shared::Money.new(amount_minor: 100, currency: "EUR"))
      end.to raise_error(Refunds::InvalidRequest, /EUR/)
      expect { refund(payment_id, 100, reason: "x" * 501) }.to raise_error(Refunds::InvalidRequest, /reason/)
      expect { refund(SecureRandom.uuid) }.to raise_error(Payments::NotFound)
      expect { refund("not-a-uuid") }.to raise_error(Payments::NotFound)
    end

    it "lets the merchant's pending balance go negative when it has already been drawn down" do
      payment_id = paid(1_000)
      other = paid(1_000, new_wallet(balance: 1_000))
      refund(payment_id)
      refund(other)
      expect(pending_balance).to eq(-2 * 29)
    end

    it "emits a merchant-visible refund.succeeded event" do
      result = refund(paid(1_000), 250)
      event = db[Jwallet::Shared::Outbox::TABLE].where(event_type: "refund.succeeded")
                                                .where(Sequel.lit("payload->>'refund_id' = ?", result["id"])).first
      expect(JSON.parse(event[:payload])).to include("merchant_id" => merchant, "amount_minor" => 250, "method" => "WALLET")
    end
  end

  describe "card refunds" do
    # A captured card payment as the card capture flow records it: an
    # attempt, a payment row and the capture journal.
    def card_payment(amount)
      order_id = new_order(merchant, amount)
      payment_id = SecureRandom.uuid
      attempt_id = SecureRandom.uuid
      Jwallet::Shared::Db.transaction(db) do
        db[Sequel[:payments][:payment_attempts]].insert(
          id: attempt_id, order_id:, capture_method: "automatic", amount:, currency: "USD",
          stripe_payment_method_id: "pm_card_visa", stripe_payment_intent_id: "pi_#{attempt_id}", status: "CAPTURED"
        )
        journal_id = Ledger.post(db, kind: "spec_card_capture", reference_type: "payments.payment", reference_id: payment_id,
                                     currency: "USD",
                                     entries: [[Ledger.platform_account(db, "stripe_pending", "USD"), -amount],
                                               [Funds.merchant_pending_account(db, merchant, "USD"), amount]])
        db[Payments::TABLE].insert(id: payment_id, order_id:, method: "CARD", amount:, fee: 0, currency: "USD",
                                   status: "SUCCEEDED", journal_id:, payment_attempt_id: attempt_id,
                                   stripe_payment_intent_id: "pi_#{attempt_id}")
      end
      payment_id
    end

    it "holds the amount in refund_in_transit until Stripe confirms, then sends it to stripe_pending" do
      payment_id = card_payment(5_000)
      in_transit = platform_balance("refund_in_transit")
      stripe_pending = platform_balance("stripe_pending")

      pending = refund(payment_id, 2_000)
      expect(pending).to include("status" => "PENDING", "resolution_journal_id" => nil)
      expect(platform_balance("refund_in_transit") - in_transit).to eq(2_000)
      expect(described_class.remaining(db, Payments.find!(db, payment_id))).to eq(3_000)

      re_id = "re_#{SecureRandom.hex(8)}"
      done = described_class.complete_card_refund(db, refund_id: pending["id"], stripe_refund_id: re_id)
      expect(done).to include("status" => "SUCCEEDED", "stripe_refund_id" => re_id)
      expect(platform_balance("refund_in_transit")).to eq(in_transit)
      expect(platform_balance("stripe_pending") - stripe_pending).to eq(2_000)
      expect(journal_sums([done["journal_id"], done["resolution_journal_id"]])).to eq([0, 0])

      expect(described_class.complete_card_refund(db, refund_id: pending["id"], stripe_refund_id: re_id)).to eq(done)
      other = refund(payment_id, 100)
      expect { described_class.complete_card_refund(db, refund_id: other["id"], stripe_refund_id: re_id) }
        .to raise_error(Refunds::Conflict, /another refund/)
    end

    it "gives the merchant the money back, once, when a refund Stripe had confirmed bounces later" do
      payment_id = card_payment(5_000)
      before = pending_balance
      stripe_pending = platform_balance("stripe_pending")
      re_id = "re_#{SecureRandom.hex(8)}"
      id = refund(payment_id, 2_000)["id"]
      done = described_class.complete_card_refund(db, refund_id: id, stripe_refund_id: re_id)

      failed = described_class.fail_card_refund(db, refund_id: id, failure_reason: "lost_or_stolen_card")
      expect(described_class.fail_card_refund(db, refund_id: id, failure_reason: "again")).to eq(failed)
      # Stripe's older "succeeded" event, delivered late, changes nothing.
      expect(described_class.complete_card_refund(db, refund_id: id, stripe_refund_id: re_id)).to eq(failed)

      expect(failed).to include("status" => "FAILED", "failure_reason" => "lost_or_stolen_card",
                                "resolution_journal_id" => done["resolution_journal_id"])
      expect(journal_sums([db[described_class::TABLE].where(id:).get(:return_journal_id)])).to eq([0])
      expect(pending_balance).to eq(before)
      expect(platform_balance("stripe_pending")).to eq(stripe_pending)
      expect(described_class.remaining(db, Payments.find!(db, payment_id))).to eq(5_000)
    end

    it "returns the money to the merchant when Stripe rejects the refund, and makes it refundable again" do
      payment_id = card_payment(5_000)
      before = pending_balance

      pending = refund(payment_id)
      expect(pending_balance).to eq(before - 5_000)
      failed = described_class.fail_card_refund(db, refund_id: pending["id"], failure_reason: "charge_disputed")

      expect(failed).to include("status" => "FAILED", "failure_reason" => "charge_disputed")
      expect(pending_balance).to eq(before)
      expect(described_class.remaining(db, Payments.find!(db, payment_id))).to eq(5_000)
      expect(described_class.fail_card_refund(db, refund_id: pending["id"], failure_reason: "again")).to eq(failed)
      expect { described_class.complete_card_refund(db, refund_id: pending["id"], stripe_refund_id: "re_#{SecureRandom.hex(8)}") }
        .to raise_error(Refunds::Conflict, /FAILED/)
    end

    it "stores Stripe's refund id while still PENDING and keeps it through completion" do
      pending = refund(card_payment(1_000))
      re_id = "re_#{SecureRandom.hex(8)}"

      attached = described_class.attach_stripe_refund(db, refund_id: pending["id"], stripe_refund_id: re_id)
      expect(attached).to include("status" => "PENDING", "stripe_refund_id" => re_id, "resolution_journal_id" => nil)
      expect(described_class.attach_stripe_refund(db, refund_id: pending["id"], stripe_refund_id: re_id)).to eq(attached)
      expect { described_class.attach_stripe_refund(db, refund_id: pending["id"], stripe_refund_id: "re_other") }
        .to raise_error(Refunds::Conflict, /already Stripe refund/)
      expect { described_class.complete_card_refund(db, refund_id: pending["id"], stripe_refund_id: "re_other") }
        .to raise_error(Refunds::Conflict, /already Stripe refund/)

      done = described_class.complete_card_refund(db, refund_id: pending["id"], stripe_refund_id: re_id)
      expect(done).to include("status" => "SUCCEEDED", "stripe_refund_id" => re_id)
    end

    it "emits refund.requested with the PaymentIntent for the refund workflow" do
      result = refund(card_payment(1_000))
      event = db[Jwallet::Shared::Outbox::TABLE].where(event_type: "refund.requested")
                                                .where(Sequel.lit("payload->>'refund_id' = ?", result["id"])).first
      expect(JSON.parse(event[:payload])).to include("stripe_payment_intent_id" => start_with("pi_"), "merchant_id" => merchant)
    end
  end

  describe "resolving" do
    it "rejects unknown refunds" do
      expect { described_class.complete_card_refund(db, refund_id: SecureRandom.uuid, stripe_refund_id: "re_x") }
        .to raise_error(Refunds::NotFound)
      expect { described_class.find!(db, "nope") }.to raise_error(Refunds::NotFound)
    end
  end
end
