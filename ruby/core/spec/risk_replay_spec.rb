# frozen_string_literal: true

require "jwallet/core/replay_report"

RSpec.describe Risk::Replay, :db do
  let(:shop) { new_merchant(fee_bps: 290) }
  let(:buyer) { new_wallet(balance: 5_000_00) }
  let(:friend) { new_wallet }

  def request = { actor: "spec", key: SecureRandom.uuid }

  def history
    Risk.with_mode("off") do
      6.times { Payments.pay_with_wallet(db, **request, order_id: new_order(shop, 20_00), wallet_id: buyer) }
      Wallet.transfer(db, **request, from_wallet_id: buyer, to_wallet_id: friend, amount: usd(900_00))
      5.times do |n|
        order_id = new_order(shop, 5_00)
        Payments::CardPayments.start(db, **request, order_id:, payment_method_id: "pm_#{n}", buyer_id: owner_of(friend))
      end
    end
  end

  def ours(report)
    people = [owner_of(buyer), owner_of(friend)]
    report.scored.select { people.include?(it.attempt.buyer_id) }
  end

  it "finds everything people did, in order, and scores it as it was then" do
    history
    report = described_class.new(db).call(attacks: false)
    found = ours(report)
    expect(found.map { it.attempt.operation }.tally).to eq("wallet_payment" => 6, "transfer" => 1, "card_payment" => 5)
    expect(found.each_cons(2)).to all(satisfy { |a, b| a.attempt.at <= b.attempt.at })
    expect(found.select(&:stopped?).map { it.verdict.reasons.first["rule"] }).to eq(["many_cards"])
    expect(Jwallet::Core::ReplayReport.new(report).to_s).to include("Honest customers and shops", "many_cards")
  end

  it "keeps what it found, for later checks to know" do
    history
    scored = ours(described_class.new(db, places: true).call(attacks: false))
    described_class.keep(db, scored)
    kept = db[Sequel[:risk][:assessments]].where(buyer_id: [owner_of(buyer), owner_of(friend)])
    expect(kept.count).to eq(12)
    expect(kept.where(operation: "transfer").first).to include(enforced: false, amount: 900_00, counterparty_id: owner_of(friend))
  end

  it "remembers the past the way the database does" do
    history
    described_class.keep(db, ours(described_class.new(db).call(attacks: false)))
    attempt = Risk::Attempt.build(id: SecureRandom.uuid, operation: "wallet_payment", amount: 100, buyer_id: owner_of(buyer),
                                  at: Time.now)
    stored = Risk::Store.new(Risk::Db.connection).history(attempt).fetch(:buyer)
    expect(stored.map(&:operation)).to eq(["transfer", *(["wallet_payment"] * 6)])
  end

  describe "the attacks" do
    let(:now) { Time.utc(2027, 5, 1) }
    let(:results) do
      memory = described_class::Memory.new(buyers: {}, shops: {})
      Risk::Replay::Attacks.new(memory, everyday(memory)).call.to_h { [it.name, it] }
    end

    # Twelve regulars who bought something every day for a month.
    def everyday(memory)
      shops = Array.new(3) { SecureRandom.uuid }
      regulars = Array.new(12) { SecureRandom.uuid }
      regulars.each { memory.buyers[it] = now - (300 * 86_400) }
      30.downto(1).flat_map { |ago| regulars.map { |buyer_id| purchase(memory, buyer_id, shops.sample, ago) } }
    end

    def purchase(memory, buyer_id, merchant_id, ago)
      row = { operation: "wallet_payment", amount: 25_00, buyer_id:, merchant_id:, at: now - (ago * 86_400) }
      memory.check(Risk::Attempt.build(id: SecureRandom.uuid, device_key: "#{buyer_id}'s phone", **row))
      Risk::Replay::History::Event.new(row:, reference_id: SecureRandom.uuid, outcome: nil, disputed_at: nil)
    end

    it "stop nearly all of what thieves try" do
      caught = results.except("One small purchase with a stolen card")
      expect(caught.size).to eq(Risk::Replay::Attacks::NAMES.size - 1)
      caught.each_value { |result| expect(result.lost.fdiv(result.moved)).to be <= 0.6, "#{result.name}: #{result.to_h}" }
    end
  end
end
