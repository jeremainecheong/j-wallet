# frozen_string_literal: true

RSpec.describe Onboarding, :db do
  let(:merchant_id) { new_merchant(verified: false) }
  let(:account_id) { "acct_#{SecureRandom.hex(8)}" }

  def application(**overrides)
    {
      merchant_id:, business_type: "company", legal_name: "Maple Books Ltd", country: "US",
      support_email: "Support@maple.example",
      representative: { first_name: "Rae", last_name: "Lin", email: "rae@maple.example" },
      people: [{ relationship: "owner", first_name: "Sam", last_name: "Ode", email: "sam@maple.example" }],
      capabilities: ["card_payments"]
    }.merge(overrides)
  end

  def submit(app = application, key: SecureRandom.uuid)
    described_class.submit_application(db, actor: "spec", key:, application: app)
  end

  def snapshot(**overrides)
    { "id" => account_id, "charges_enabled" => true, "payouts_enabled" => true, "details_submitted" => true,
      "capabilities" => { "transfers" => "active", "card_payments" => "active" },
      "requirements" => { "currently_due" => [], "eventually_due" => [], "past_due" => [],
                          "pending_verification" => [], "disabled_reason" => nil, "current_deadline" => nil } }
      .merge(overrides)
  end

  def onboard!
    submit
    described_class.record_connected_account(db, merchant_id:, stripe_account_id: account_id)
  end

  def events(type) = db[Jwallet::Shared::Outbox::TABLE].where(partition_key: merchant_id, event_type: type).all

  describe ".submit_application" do
    it "records the entity, people and capabilities once per key, always requesting transfers" do
      key = SecureRandom.uuid
      expect(submit(key:)).to eq("merchant_id" => merchant_id, "status" => "ACCOUNT_PENDING")
      expect(submit(key:)).to eq("merchant_id" => merchant_id, "status" => "ACCOUNT_PENDING")

      expect(db[described_class::PEOPLE].where(merchant_id:).select_map(:relationship)).to contain_exactly("representative",
                                                                                                           "owner")
      expect(described_class.requested_capabilities(db, merchant_id)).to eq(%w[card_payments transfers])
      expect(db[described_class::LEGAL_ENTITIES].where(merchant_id:).get(:support_email)).to eq("support@maple.example")
      expect(events("merchant.onboarding_submitted").size).to eq(1)
    end

    it "refuses a second application and invalid input" do
      submit
      expect { submit }.to raise_error(Onboarding::AlreadySubmitted)
      expect { submit(application(country: "usa")) }.to raise_error(Onboarding::InvalidRequest, /country/)
      expect { submit(application(capabilities: ["crypto"])) }.to raise_error(Onboarding::InvalidRequest, /crypto/)
      expect { submit(application(representative: nil)) }.to raise_error(Onboarding::InvalidRequest, /representative/)
    end
  end

  describe ".connected_account_request and .record_connected_account" do
    it "gives the workflow a durable key and records the account id once" do
      submit
      request = described_class.connected_account_request(db, merchant_id)
      expect(request).to include("stripe_account_id" => nil, "country" => "US", "business_type" => "company",
                                 "requested_capabilities" => %w[card_payments transfers])
      expect(described_class.connected_account_request(db, merchant_id)["idempotency_key"]).to eq(request["idempotency_key"])

      2.times { described_class.record_connected_account(db, merchant_id:, stripe_account_id: account_id) }
      expect(described_class.connected_account_request(db, merchant_id)["stripe_account_id"]).to eq(account_id)
      expect(described_class.merchant_id_for_account(db, account_id)).to eq(merchant_id)
      expect(events("merchant.connected_account_created").size).to eq(1)
      expect { described_class.record_connected_account(db, merchant_id:, stripe_account_id: "acct_other") }
        .to raise_error(Onboarding::Conflict)
    end

    it "needs an application first" do
      expect { described_class.connected_account_request(db, merchant_id) }.to raise_error(Onboarding::NotSubmitted)
    end
  end

  describe ".apply_account" do
    before { onboard! }

    it "starts with nothing eligible" do
      status = described_class.status(db, merchant_id)
      expect(status["verification_status"]).to eq("ACCOUNT_PENDING")
      expect(status["eligibility"]["accept_payments"]).to eq("eligible" => false, "reasons" => ["capability_transfers_inactive"])
    end

    it "turns Stripe's verified account into eligibility and emits one event per change" do
      now = Time.now.utc
      described_class.apply_account(db, snapshot: snapshot, observed_at: now.iso8601(6))
      status = described_class.apply_account(db, snapshot: snapshot, observed_at: (now + 1).iso8601(6))

      expect(status).to include("verification_status" => "VERIFIED", "charges_enabled" => true, "payouts_enabled" => true)
      expect(status["eligibility"].values.map { |d| d["eligible"] }).to eq([true, true])
      expect(Merchants.payout_destination(db, merchant_id)).to eq(stripe_account_id: account_id, payouts_enabled: true,
                                                                  eligible: true, reasons: [])
      expect(events("merchant.verification_updated").size).to eq(1)
    end

    it "ignores a snapshot older than the one applied" do
      now = Time.now.utc
      described_class.apply_account(db, snapshot: snapshot, observed_at: now.iso8601(6))
      stale = snapshot("payouts_enabled" => false, "capabilities" => { "transfers" => "inactive" })
      status = described_class.apply_account(db, snapshot: stale, observed_at: (now - 60).iso8601(6))
      expect(status["verification_status"]).to eq("VERIFIED")
    end

    it "restricts when requirements fall past due, and lists what the merchant must provide" do
      overdue = snapshot("payouts_enabled" => false, "capabilities" => { "transfers" => "inactive" },
                         "requirements" => snapshot["requirements"].merge("past_due" => ["individual.verification.document"],
                                                                          "disabled_reason" => "requirements.past_due"))
      status = described_class.apply_account(db, snapshot: overdue, observed_at: Time.now.utc.iso8601(6))
      expect(status["verification_status"]).to eq("RESTRICTED")
      expect(status["next_actions"]).to eq(["individual.verification.document"])
      expect { described_class.require_eligible!(db, merchant_id, "accept_payments") }
        .to raise_error(Onboarding::NotEligible, /requirements_past_due/)
    end

    it "rejects a snapshot for an unknown account" do
      expect { described_class.apply_account(db, snapshot: snapshot("id" => "acct_nobody"), observed_at: Time.now.utc.iso8601) }
        .to raise_error(Onboarding::InvalidRequest)
    end
  end

  describe "restrictions" do
    before do
      onboard!
      described_class.apply_account(db, snapshot: snapshot, observed_at: Time.now.utc.iso8601(6))
    end

    it "stops one product until lifted" do
      key = SecureRandom.uuid
      restriction = described_class.restrict(db, actor: "ops:amy", key:, merchant_id:, product: "receive_payouts",
                                                 reason: "fraud_review")
      expect(described_class.restrict(db, actor: "ops:amy", key:, merchant_id:, product: "receive_payouts",
                                          reason: "fraud_review"))
        .to eq(restriction)
      expect(described_class.require_eligible!(db, merchant_id, "accept_payments")).to be(true)
      expect(Merchants.payout_destination(db, merchant_id)).to include(eligible: false, reasons: ["restricted:fraud_review"])

      lifted = described_class.lift_restriction(db, actor: "ops:amy", restriction_id: restriction["restriction_id"])
      expect(lifted["lifted"]).to be(true)
      expect(described_class.require_eligible!(db, merchant_id, "receive_payouts")).to be(true)
      expect(events("merchant.restriction_lifted").size).to eq(1)
    end
  end

  it "has no payout destination before an account exists" do
    expect(Merchants.payout_destination(db, merchant_id)).to be_nil
  end

  describe "taking payments" do
    def create_order(merchant)
      Orders.create(db, actor: "spec", key: SecureRandom.uuid, merchant_id: merchant, intent: "CAPTURE", amount: usd(500))
    end

    it "refuses orders until the merchant is verified" do
      expect { create_order(merchant_id) }.to raise_error(Onboarding::NotEligible, /no_connected_account/)
      onboard!
      expect { create_order(merchant_id) }.to raise_error(Onboarding::NotEligible, /capability_transfers_inactive/)
      described_class.apply_account(db, snapshot: snapshot, observed_at: Time.now.utc.iso8601(6))
      expect(create_order(merchant_id)).to include("status" => "CREATED")
    end

    it "refuses payment of an existing order once payments are restricted" do
      merchant = new_merchant
      order_id = create_order(merchant).fetch("id")
      described_class.restrict(db, actor: "ops:amy", key: SecureRandom.uuid, merchant_id: merchant,
                                   product: "accept_payments", reason: "kyb_review")
      expect do
        Payments.pay_with_wallet(db, actor: "spec", key: SecureRandom.uuid, order_id:, wallet_id: new_wallet(balance: 1_000))
      end
        .to raise_error(Onboarding::NotEligible, /restricted:kyb_review/)
    end
  end
end
