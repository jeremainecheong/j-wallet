# frozen_string_literal: true

RSpec.describe Identity, :db do
  let(:buyer) { SecureRandom.uuid }

  def submit(first_name: "Ada", last_name: "Lovelace", country: "GB", key: SecureRandom.uuid, buyer_id: buyer)
    described_class.submit_profile(db, actor: "buyer:#{buyer_id}", key:, buyer_id:, first_name:, last_name:, country:)
  end

  def start(key: SecureRandom.uuid) = described_class.start_verification(db, actor: "buyer:#{buyer}", key:, buyer_id: buyer)

  def session_for(check) = "vs_#{check.fetch('check_id').delete('-')[0, 20]}"

  def apply(session_id, status, at: Time.now.utc, error: nil)
    snapshot = { "id" => session_id, "status" => status, "last_error" => error && { "code" => error } }
    described_class.apply_verification(db, snapshot:, observed_at: at.iso8601(6))
  end

  def started_session
    check = start
    session_id = session_for(check)
    described_class.record_verification_session(db, check_id: check["check_id"], session_id:)
    session_id
  end

  def events(type) = db[Sequel[:integration][:outbox]].where(partition_key: buyer, event_type: type).order(:created_at).all

  it "treats a buyer it has never seen as UNVERIFIED with the lowest limits" do
    status = described_class.status(db, buyer)
    expect(status).to include("tier" => "UNVERIFIED", "profile" => nil, "verification" => nil,
                              "next_action" => "submit_profile")
    expect(status["limits"]).to include("max_balance_minor" => 250_00, "max_send_minor" => 0, "window_days" => 30)
  end

  describe ".submit_profile" do
    it "makes the buyer BASIC and says so once" do
      status = submit
      expect(status).to include("tier" => "BASIC", "next_action" => "verify_identity")
      expect(status["profile"]).to include("first_name" => "Ada", "country" => "GB", "version" => 1)
      submit # same facts, new key: nothing changes
      expect(events("buyer.tier_changed").size).to eq(1)
    end

    it "replays a retried request and rejects a reused key" do
      key = SecureRandom.uuid
      submit(key:)
      expect(submit(key:)["tier"]).to eq("BASIC")
      expect { submit(key:, first_name: "Grace") }.to raise_error(Idempotency::KeyReused)
    end

    it "rejects bad input" do
      expect { submit(first_name: "") }.to raise_error(Identity::InvalidRequest, /first_name/)
      expect { submit(last_name: "x" * 101) }.to raise_error(Identity::InvalidRequest, /last_name/)
      expect { submit(country: "GBR") }.to raise_error(Identity::InvalidRequest, /country/)
      expect { submit(buyer_id: "nope") }.to raise_error(Identity::InvalidRequest, /buyer_id/)
    end
  end

  describe "verification" do
    it "needs a profile first" do
      expect { start }.to raise_error(Identity::Conflict, /profile/)
    end

    it "keeps one open check per profile and records its Stripe session once" do
      submit
      check = start
      expect(check).to include("buyer_id" => buyer, "status" => "PENDING", "session_id" => nil)
      expect(check["idempotency_key"]).to eq("identity-check-#{check['check_id']}")
      expect(start["check_id"]).to eq(check["check_id"])

      session_id = session_for(check)
      described_class.record_verification_session(db, check_id: check["check_id"], session_id:)
      described_class.record_verification_session(db, check_id: check["check_id"], session_id:)
      expect do
        described_class.record_verification_session(db, check_id: check["check_id"], session_id: "vs_other")
      end.to raise_error(Identity::Conflict)
      expect(described_class.buyer_id_for_session(db, session_id)).to eq(buyer)
    end

    it "becomes VERIFIED when Stripe verifies the session, and stays so on late or stale snapshots" do
      submit
      session_id = started_session
      apply(session_id, "processing", at: Time.now.utc - 10)
      expect(described_class.status(db, buyer)).to include("tier" => "BASIC", "next_action" => "wait")

      status = apply(session_id, "verified")
      expect(status).to include("tier" => "VERIFIED", "next_action" => "none")
      expect(status["limits"]).to include("max_balance_minor" => nil, "send_window_minor" => nil)
      expect(status["verification"]).to include("status" => "VERIFIED", "provider" => "stripe_identity", "current" => true)

      apply(session_id, "processing", at: Time.now.utc - 60) # older than what is stored
      apply(session_id, "requires_input", error: "document_expired") # never undoes a pass
      expect(described_class.status(db, buyer)["tier"]).to eq("VERIFIED")
      expect(events("buyer.tier_changed").map { |e| JSON.parse(e[:payload])["tier"] }).to eq(%w[BASIC VERIFIED])
      expect { start }.to raise_error(Identity::Conflict, /already verified/)
    end

    it "asks the buyer to try again when Stripe needs more input" do
      submit
      session_id = started_session
      status = apply(session_id, "requires_input", error: "document_unverified_other")
      expect(status).to include("tier" => "BASIC", "next_action" => "verify_identity")
      expect(status["verification"]).to include("status" => "REQUIRES_INPUT", "last_error_code" => "document_unverified_other")
      # The open check is reused, so the buyer resumes the same session.
      expect(start["session_id"]).to eq(session_id)
    end

    it "drops back to BASIC when a verified fact changes" do
      submit
      apply(started_session, "verified")
      status = submit(last_name: "Byron")
      expect(status).to include("tier" => "BASIC", "next_action" => "verify_identity")
      expect(status["verification"]).to include("current" => false)
      expect(start["status"]).to eq("PENDING")
    end

    it "rejects snapshots it cannot place" do
      expect { apply("vs_unknown", "verified") }.to raise_error(Identity::InvalidRequest, /no check/)
      expect { apply("acct_1", "verified") }.to raise_error(Identity::InvalidRequest)
      expect { apply("vs_1", "approved") }.to raise_error(Identity::InvalidRequest, /status/)
    end
  end

  describe ".verify_for_test" do
    it "gives the buyer a sample profile and a passed sandbox check, once" do
      key = SecureRandom.uuid
      status = described_class.verify_for_test(db, actor: "spec", key:, buyer_id: buyer)
      expect(status).to include("tier" => "VERIFIED")
      expect(status["verification"]).to include("provider" => "sandbox")
      described_class.verify_for_test(db, actor: "spec", key: SecureRandom.uuid, buyer_id: buyer)
      expect(db[Identity::CHECKS].where(buyer_id: buyer).count).to eq(1)
    end
  end

  describe "restrictions" do
    it "shows up in the policy until lifted" do
      restriction = described_class.restrict(db, actor: "ops:ann", key: SecureRandom.uuid, buyer_id: buyer,
                                                 product: "send_money", reason: "unusual activity")
      expect(described_class.policy(db, buyer).restricted?("send_money")).to be(true)
      expect(described_class.status(db, buyer)["restrictions"].map { |r| r["product"] }).to eq(["send_money"])

      lifted = described_class.lift_restriction(db, actor: "ops:bo", restriction_id: restriction["restriction_id"])
      expect(lifted).to include("lifted" => true)
      expect(described_class.policy(db, buyer).restricted?("send_money")).to be(false)
    end

    it "reads several buyers' policies in one statement" do
      other = SecureRandom.uuid
      described_class.verify_for_test(db, actor: "spec", key: SecureRandom.uuid, buyer_id: buyer)
      described_class.restrict(db, actor: "ops:ann", key: SecureRandom.uuid, buyer_id: other,
                                   product: "top_up", reason: "unusual activity")
      policies = described_class.policies(db, [buyer, other.upcase])
      expect(policies[buyer]).to have_attributes(tier: "VERIFIED", restricted: [])
      expect(policies[other.upcase]).to have_attributes(tier: "UNVERIFIED")
      expect(policies[other.upcase].restricted?("top_up")).to be(true)
    end

    it "rejects unknown products and missing reasons" do
      expect do
        described_class.restrict(db, actor: "ops", key: SecureRandom.uuid, buyer_id: buyer, product: "pay", reason: "x")
      end.to raise_error(Identity::InvalidRequest)
      expect do
        described_class.restrict(db, actor: "ops", key: SecureRandom.uuid, buyer_id: buyer, product: "top_up", reason: " ")
      end.to raise_error(Identity::InvalidRequest)
    end
  end
end
