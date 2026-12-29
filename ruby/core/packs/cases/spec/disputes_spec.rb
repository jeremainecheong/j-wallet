# frozen_string_literal: true

RSpec.describe Disputes, :db do
  let!(:merchant_id) { new_merchant }
  let(:payment_id) { SecureRandom.uuid }
  let(:payment_intent_id) { "pi_#{SecureRandom.hex(8)}" }
  let(:stripe_dispute_id) { "dp_#{SecureRandom.hex(8)}" }

  before do
    allow(Payments::CardPayments).to receive(:card_payment_for_intent) do |_db, pi|
      next nil unless pi == payment_intent_id

      { "payment_id" => payment_id, "merchant_id" => merchant_id, "amount_minor" => 10_000, "currency" => "USD" }
    end
  end

  def withdrawal_bt = { "id" => "txn_w", "amount" => -10_000, "fee" => 1_500 }
  def reinstatement_bt = { "id" => "txn_r", "amount" => 10_000, "fee" => 0 }

  def stripe_dispute(status:, balance_transactions: [withdrawal_bt], payment_intent: payment_intent_id)
    {
      "id" => stripe_dispute_id, "object" => "dispute", "amount" => 10_000, "currency" => "usd",
      "charge" => "ch_#{stripe_dispute_id}", "payment_intent" => payment_intent, "reason" => "fraudulent",
      "status" => status, "created" => 1_796_550_000, "evidence_details" => { "due_by" => 1_797_400_000 },
      "balance_transactions" => balance_transactions
    }
  end

  def apply(status, event: "evt_#{SecureRandom.hex(6)}", **)
    described_class.apply_stripe_dispute(db, dispute: stripe_dispute(status:, **), stripe_event_id: event)
  end

  def kinds(dispute) = dispute.fetch("movements").map { |m| m.fetch("kind") }.sort
  def held = Funds.bucket_balance(db, merchant_id, :held, "USD")
  def pending = Funds.merchant_pending_balance(db, merchant_id, "USD")

  describe ".list" do
    it "pages through one merchant's cases newest first" do
      first = apply("needs_response")
      later = stripe_dispute(status: "needs_response").merge("id" => "dp_#{SecureRandom.hex(8)}", "created" => 1_796_560_000)
      second = described_class.apply_stripe_dispute(db, dispute: later)

      page, has_more = described_class.list(db, merchant_id:, limit: 1)
      expect(page.map { it["dispute_id"] }).to eq([second["dispute_id"]])
      expect(has_more).to be(true)
      rest, more = described_class.list(db, merchant_id:, starting_after: second["dispute_id"])
      expect(rest.map { it["dispute_id"] }).to eq([first["dispute_id"]])
      expect(more).to be(false)
      expect(described_class.list(db, merchant_id: new_merchant).first).to eq([])
      expect { described_class.list(db, merchant_id:, limit: 101) }.to raise_error(Disputes::InvalidRequest)
    end
  end

  it "opens a case on a withdrawn chargeback, holds the merchant's funds and charges the fee" do
    outstanding = platform_balance("disputes_outstanding")
    stripe = platform_balance("stripe_available")

    dispute = apply("needs_response")

    expect(dispute).to include("status" => "NEEDS_RESPONSE", "merchant_id" => merchant_id, "payment_id" => payment_id,
                               "amount_minor" => 10_000, "currency" => "USD", "reason" => "fraudulent", "disposition" => nil)
    expect(kinds(dispute)).to eq(%w[FEE HOLD WITHDRAWAL])
    expect(held).to eq(10_000)
    expect(pending).to eq(-11_500)
    expect(platform_balance("disputes_outstanding") - outstanding).to eq(-10_000)
    expect(platform_balance("stripe_available") - stripe).to eq(11_500)
    expect(journal_sums(dispute["movements"].map { |m| m["journal_id"] })).to all(eq(0))
  end

  it "applies each Stripe event once and ignores stale statuses" do
    apply("needs_response", event: "evt_1")
    apply("under_review", event: "evt_2")
    again = apply("needs_response", event: "evt_1")
    stale = apply("needs_response", event: "evt_3")

    expect(again["status"]).to eq("UNDER_REVIEW")
    expect(stale["status"]).to eq("UNDER_REVIEW")
    expect(kinds(stale)).to eq(%w[FEE HOLD WITHDRAWAL])
    expect(db[Disputes::EVENTS].where(dispute_id: stale["dispute_id"]).select_map(:kind)).to contain_exactly(
      "opened", "stripe_update", "stripe_update"
    )
  end

  it "returns the money to the merchant when the dispute is won, but keeps the fee" do
    apply("needs_response")
    won = apply("won", balance_transactions: [withdrawal_bt, reinstatement_bt])

    expect(won).to include("status" => "WON", "disposition" => "WON")
    expect(won["closed_at"]).not_to be_nil
    expect(kinds(won)).to eq(%w[FEE HOLD HOLD_RELEASE REINSTATEMENT WITHDRAWAL])
    expect(held).to eq(0)
    expect(pending).to eq(-1_500)
  end

  it "debits the held funds when the dispute is lost, netting disputes_outstanding to zero" do
    outstanding = platform_balance("disputes_outstanding")
    apply("needs_response")
    lost = apply("lost")

    expect(lost).to include("status" => "LOST", "disposition" => "LOST")
    expect(kinds(lost)).to eq(%w[FEE HOLD LOSS WITHDRAWAL])
    expect(held).to eq(0)
    expect(pending).to eq(-11_500)
    expect(platform_balance("disputes_outstanding")).to eq(outstanding)
  end

  it "books nothing for an inquiry where Stripe withdrew no money" do
    dispute = apply("warning_needs_response", balance_transactions: [])
    closed = apply("warning_closed", balance_transactions: [])

    expect(dispute["movements"]).to be_empty
    expect(closed).to include("status" => "WARNING_CLOSED", "disposition" => "WARNING_CLOSED")
    expect(closed["movements"]).to be_empty
  end

  it "matches a dispute that arrived before its capture once the capture is known" do
    unmatched = described_class.apply_stripe_dispute(db, dispute: stripe_dispute(status: "needs_response",
                                                                                 payment_intent: "pi_not_yet_recorded"))
    expect(unmatched).to include("merchant_id" => nil)
    expect(held).to eq(0)

    allow(Payments::CardPayments).to receive(:card_payment_for_intent)
      .and_return({ "payment_id" => payment_id, "merchant_id" => merchant_id, "amount_minor" => 10_000, "currency" => "USD" })
    matched = described_class.apply_stripe_dispute(db, dispute: stripe_dispute(status: "under_review",
                                                                               payment_intent: "pi_not_yet_recorded"))

    expect(matched).to include("merchant_id" => merchant_id, "payment_id" => payment_id)
    expect(kinds(matched)).to eq(%w[FEE HOLD WITHDRAWAL])
    expect(held).to eq(10_000)
    events = db[Jwallet::Shared::Outbox::TABLE].where(partition_key: matched["dispute_id"]).select_map(:event_type)
    expect(events).to include("dispute.created")
  end

  it "lets the platform bear a dispute it cannot match to a merchant" do
    losses = platform_balance("dispute_losses")
    apply("needs_response", payment_intent: "pi_unknown")
    lost = apply("lost", payment_intent: "pi_unknown")

    expect(lost["merchant_id"]).to be_nil
    expect(kinds(lost)).to eq(%w[FEE LOSS WITHDRAWAL])
    expect(platform_balance("dispute_losses") - losses).to eq(-11_500)
  end

  it "holds nothing from a merchant whose dispute was lost before it could be matched" do
    calls = 0
    allow(Payments::CardPayments).to receive(:card_payment_for_intent) do
      { "payment_id" => payment_id, "merchant_id" => merchant_id } if (calls += 1) > 1
    end
    apply("lost")

    late = apply("lost")

    expect(late).to include("merchant_id" => merchant_id, "status" => "LOST")
    expect(kinds(late)).to eq(%w[FEE LOSS WITHDRAWAL])
    expect([held, pending]).to eq([0, 0])
  end

  it "writes merchant events to the outbox" do
    dispute = apply("needs_response")
    apply("lost")

    outbox = db[Jwallet::Shared::Outbox::TABLE].where(partition_key: dispute["dispute_id"])
    events = outbox.order(:created_at).select_map(:event_type)
    expect(events).to eq(%w[dispute.created dispute.closed])
  end

  describe "evidence" do
    it "saves a draft once per key, then records submission and Stripe's answer" do
      dispute = apply("needs_response")
      id = dispute["dispute_id"]
      saved = described_class.save_evidence(db, actor: "ops:ana", key: SecureRandom.uuid, dispute_id: id,
                                                evidence: { "product_description" => "Box set", "customer_name" => "" })
      expect(saved["evidence"]).to eq("product_description" => "Box set")

      submitted = described_class.record_submission(db, dispute_id: id, actor: "ops:ana",
                                                        dispute: stripe_dispute(status: "under_review"))
      expect(submitted["status"]).to eq("UNDER_REVIEW")
      expect(submitted["evidence_submitted_at"]).not_to be_nil
      expect do
        described_class.save_evidence(db, actor: "ops:ana", key: SecureRandom.uuid, dispute_id: id, evidence: {})
      end.to raise_error(Disputes::InvalidState)
    end

    it "rejects fields Stripe does not accept" do
      id = apply("needs_response")["dispute_id"]
      expect do
        described_class.save_evidence(db, actor: "ops", key: SecureRandom.uuid, dispute_id: id,
                                          evidence: { "favourite_colour" => "blue" })
      end.to raise_error(Disputes::InvalidRequest, /favourite_colour/)
    end

    it "records acceptance as its own disposition and books the loss" do
      id = apply("needs_response")["dispute_id"]
      accepted = described_class.record_acceptance(db, dispute_id: id, actor: "ops:ana", reason: "item not shipped",
                                                       dispute: stripe_dispute(status: "lost"))

      expect(accepted).to include("status" => "LOST", "disposition" => "ACCEPTED")
      expect(kinds(accepted)).to include("LOSS")
    end
  end
end
