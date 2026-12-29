# frozen_string_literal: true

require "jwallet/core/risk_service"

# What staff decide, over the wire: who may, and what happens to the money.
RSpec.describe Jwallet::Core::RiskService, :db do
  around do |example|
    Jwallet::Shared::FieldCipher.default = Jwallet::Shared::FieldCipher.new("spec:#{'0f' * 32}")
    Risk.with_mode("enforce") { example.run }
    Risk.flush
    Jwallet::Shared::FieldCipher.default = nil
  end

  let(:v1) { Jwallet::Core::V1 }
  let(:service) { described_class.new(db:) }
  let(:shop) { new_merchant(fee_bps: 290) }
  let(:sender) { new_wallet(balance: 500_00) }
  let(:friend) { new_wallet }
  let(:order_id) { new_order(shop, 100_00) }
  let(:token) { staff("OPERATOR") }

  def staff(role)
    email = "ops-#{SecureRandom.hex(6)}@example.com"
    id = Operators.create(db, email:, name: "Sam #{SecureRandom.hex(3)}", role:, actor: "spec").fetch("operator_id")
    Operators.open_session(db, operator_id: id, via: "spec").fetch("token")
  end

  def give_email(buyer_id)
    "buyer-#{SecureRandom.hex(6)}@example.com".tap do |email|
      db[Sequel[:identity][:buyer_accounts]].insert(buyer_id:, email:)
    end
  end

  def looks(action)
    reasons = [{ "rule" => "many_cards", "points" => 80, "text" => "5 different cards tried in 10 minutes" }]
    allow(Risk::Judge).to receive(:call).and_return(Risk::Verdict.of(action, score: 80, reasons:))
  end

  def pay = Payments.pay_with_wallet(db, actor: "spec", key: SecureRandom.uuid, order_id:, wallet_id: sender)

  def card = @card ||= "pm_#{SecureRandom.hex(6)}"

  def pay_by_card
    attempt = Payments::CardPayments.start(db, actor: "spec", key: SecureRandom.uuid, order_id:, payment_method_id: card,
                                               buyer_id: owner_of(sender))
    intent = { "id" => "pi_#{SecureRandom.hex(12)}", "amount" => 100_00, "currency" => "usd", "status" => "succeeded",
               "amount_received" => 100_00, "metadata" => { "jwallet_attempt_id" => attempt["attempt_id"] } }
    Payments::CardPayments.apply_payment_intent(db, attempt_id: attempt["attempt_id"], payment_intent: intent, source: "api")
  end

  def send_money(amount: 100_00)
    Wallet.transfer(db, actor: "spec", key: SecureRandom.uuid, from_wallet_id: sender, to_wallet_id: friend, amount: usd(amount))
  end

  def review(**where) = db[Risk::Reviews::TABLE].where(**where).reverse(:created_at).first
  def order_review = review(order_id:)
  def held = Funds.bucket_balance(db, shop, :held, "USD")
  def pending = Funds.merchant_pending_balance(db, shop, "USD")
  def entries(value) = db[Risk::Entries::TABLE].where(value:, removed_at: nil).select_map(%i[kind treatment])
  def emails(review) = db[Sequel[:integration][:emails]].where(Sequel.like(:dedupe_key, "%#{review[:id]}%")).select_map(:template)

  def decide(review, approve, token: self.token, **)
    service.decide_risk_review(v1::DecideRiskReviewRequest.new(operator_token: token, review_id: review[:id], approve:, **), nil)
  end

  def refused(code) = raise_error(GRPC::BadStatus) { expect(it.metadata["error-code"]).to eq(code) }

  describe "a payment kept back" do
    before { looks("HOLD") }

    it "goes to the shop once somebody says it was fine" do
      pay
      expect(decide(order_review, true, note: "Known customer", remember: ["buyer"]).status).to eq("APPROVED")
      expect([held, pending]).to eq([0, 97_10])
      expect(order_review).to include(status: "APPROVED", note: "Known customer")
      expect(entries(owner_of(sender))).to eq([%w[buyer TRUST]])
      written = db[Audit::EVENTS].where(target: "risk_review:#{order_review[:id]}").select_map(:action)
      expect(written).to eq(["risk.review_approved"])
    end

    it "goes back to the customer when it was fraud, once, however often the button is pressed" do
      pay
      answers = Array.new(2) { decide(order_review, false) }
      expect(answers.map { it.refunds.map(&:id) }.uniq.size).to eq(1)
      expect(answers.first.refunds.first.status).to eq(:REFUND_STATUS_SUCCEEDED)
      expect(balance_of(sender)).to eq(500_00)
      expect(held).to eq(0)
      expect(order_review[:status]).to eq("DECLINED")
    end

    it "gives a card refund to be sent, and stops the card and browser from now on" do
      Risk.with_origin(Risk::Origin.new(address: nil, device: browser = "browser-#{SecureRandom.hex(4)}")) { pay_by_card }
      Risk.flush
      answer = decide(order_review, false, remember: %w[card device])
      expect(answer.refunds.map { [it.payment_type, it.status] }).to eq([["CARD", :REFUND_STATUS_PENDING]])
      expect(entries(card) + entries(browser)).to eq([%w[card BLOCK], %w[device BLOCK]])
    end

    it "refunds only what the shop has not refunded already" do
      pay
      Refunds.create_for_order(db, actor: "spec", key: SecureRandom.uuid, order_id:, amount: usd(30_00))
      expect(decide(order_review, false).refunds.sum { it.amount.amount_minor }).to eq(70_00)
      expect(balance_of(sender)).to eq(500_00)
    end

    it "is settled by one person when two decide at the same moment" do
      pay
      people = Array.new(2) { staff("OPERATOR") }
      found = order_review
      results = people.zip([true, false]).map do |token, approve|
        Thread.new do
          decide(found, approve, token:).status
        rescue GRPC::BadStatus => e
          e.metadata["error-code"]
        end
      end.map(&:value)
      expect(results).to include("already_decided")
      expect((results - ["already_decided"]).size).to eq(1)
      expect(held).to eq(0)
    end
  end

  describe "a transfer that waits" do
    before do
      looks("HOLD")
      give_email(owner_of(sender))
    end

    def waiting = review(buyer_id: owner_of(sender), operation: "transfer")

    it "may be sent once more after a yes, and the sender hears of it" do
      expect { send_money }.to raise_error(Risk::Refused)
      decide(waiting, true)
      expect(emails(waiting)).to eq(["check_passed"])
      send_money
      expect(balance_of(friend)).to eq(100_00)
    end

    it "stays stopped after a no, and the sender hears of that" do
      expect { send_money }.to raise_error(Risk::Refused)
      decide(waiting, false)
      expect(emails(waiting)).to eq(["check_failed"])
      allow(Risk::Judge).to receive(:call).and_call_original
      expect { send_money(amount: 1_00) }.to raise_error(Risk::Refused) { expect(it.code).to eq("stopped_for_safety") }
    end
  end

  it "lets nobody decide who only looks, or whose session has ended" do
    looks("HOLD")
    pay
    expect { decide(order_review, true, token: staff("VIEWER")) }.to refused("not_allowed")
    expect { decide(order_review, true, token: "ops_made_up") }.to refused("session_ended")
    expect { decide({ id: SecureRandom.uuid }, true) }.to refused("no_such_review")
    expect { decide(order_review, true, remember: ["card"]) }.to refused("parameter_invalid")
    expect(order_review[:status]).to eq("OPEN")
  end

  it "stops a customer by their email address until the entry is removed" do
    email = give_email(buyer_id = SecureRandom.uuid)
    add = lambda do |trust|
      service.add_risk_entry(v1::AddRiskEntryRequest.new(operator_token: token, kind: "buyer", value: email, trust:), nil).id
    end
    first = add[false]
    expect(add[false]).to eq(first)
    expect(entries(buyer_id)).to eq([%w[buyer BLOCK]])
    second = add[true]
    expect(entries(buyer_id)).to eq([%w[buyer TRUST]])
    service.remove_risk_entry(v1::RemoveRiskEntryRequest.new(operator_token: token, id: second), nil)
    expect(entries(buyer_id)).to be_empty
    nobody = v1::AddRiskEntryRequest.new(operator_token: token, kind: "buyer", value: "nobody@nowhere.example")
    expect { service.add_risk_entry(nobody, nil) }.to refused("parameter_invalid")
  end

  describe "rules staff write" do
    let(:admin) { staff("ADMIN") }

    def rule(comparison: "at_least", signal: "amount", action: "HOLD")
      condition = v1::RiskCondition.new(signal:, op: comparison, value: 3_000_00)
      v1::RiskRule.new(name: "Very large transfers", operation: "transfer", action:, conditions: [condition])
    end

    it "are tried on the past first, then followed, then forgotten" do
      send_money(amount: 5_00)
      Risk.flush
      trial = service.try_risk_rule(v1::TryRiskRuleRequest.new(operator_token: token, rule: rule(comparison: "at_most")), nil)
      expect(trial.matched).to be_between(1, trial.checked)
      expect(trial.matched_amount.amount_minor).to be >= 5_00

      id = service.add_risk_rule(v1::AddRiskRuleRequest.new(operator_token: admin, rule:), nil).id
      Risk::CustomRules.forget!
      expect(Risk::CustomRules.current.find { it.id == id }).to have_attributes(name: "Very large transfers", action: "HOLD")
      service.remove_risk_rule(v1::RemoveRiskRuleRequest.new(operator_token: admin, id:), nil)
      Risk::CustomRules.forget!
      expect(Risk::CustomRules.current.map(&:id)).not_to include(id)
    end

    it "are only for administrators, and must make sense" do
      add = ->(token, rule) { service.add_risk_rule(v1::AddRiskRuleRequest.new(operator_token: token, rule:), nil) }
      expect { add[token, rule] }.to refused("not_allowed")
      expect { add[admin, rule(signal: "shoe_size")] }.to refused("parameter_invalid")
      expect { add[admin, rule(comparison: "is")] }.to refused("parameter_invalid")
      expect { add[admin, rule(action: "EXPLODE")] }.to refused("parameter_invalid")
    end
  end

  describe "a shop's own view" do
    def protection = service.get_shop_protection(v1::GetShopProtectionRequest.new(merchant_id: shop), nil)

    def set(strictness, guest_limit)
      request = v1::UpdateShopProtectionRequest.new(merchant_id: shop, strictness:, guest_limit:, actor: "spec")
      service.update_shop_protection(request, nil)
    end

    it "says what was kept back and stopped, in words, without who it was" do
      looks("HOLD")
      pay
      looks("BLOCK")
      blocked = new_order(shop, 20_00)
      expect { Payments.pay_with_wallet(db, actor: "spec", key: SecureRandom.uuid, order_id: blocked, wallet_id: sender) }
        .to raise_error(Risk::Refused)
      Risk.flush
      seen = protection
      expect(seen).to have_attributes(strictness: "STANDARD", guest_limit: 0, checked: 2, stopped: 1, checking: 1)
      expect(seen.checking_amount.amount_minor).to eq(100_00)
      expect(seen.payments.map { [it.order_id, it.status] }).to contain_exactly([blocked, "STOPPED"], [order_id, "CHECKING"])
      expect(seen.payments.flat_map(&:reasons).uniq).to eq(["Several cards were tried within minutes"])
      decide(order_review, false)
      expect(protection.payments.map(&:status)).to contain_exactly("STOPPED", "REFUNDED")
    end

    it "lets the shop choose how careful to be" do
      expect(set("STRICT", 50_00)).to have_attributes(strictness: "STRICT", guest_limit: 50_00)
      expect(set("RELAXED", 0)).to have_attributes(strictness: "RELAXED", guest_limit: 0)
      expect { set("PARANOID", 0) }.to refused("parameter_invalid")
      expect { set("STRICT", 5) }.to refused("parameter_invalid")
    end
  end
end
