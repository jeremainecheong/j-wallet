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

  it "sees across payments what no single check could, when somebody watches" do
    watched = described_class::Watcher.new
    alone, together = [nil, watched].map do |watcher|
      people = Array.new(5) { SecureRandom.uuid }
      memory = described_class::Memory.new(buyers: people.to_h { [it, Time.now - 10_000_000] }, shops: {}, watcher:)
      people.each_cons(2).with_index.map do |(from, to), n|
        attempt = Risk::Attempt.build(id: SecureRandom.uuid, operation: "transfer", amount: 100_00 - n, buyer_id: from,
                                      counterparty_id: to, at: Time.now - 3_000 + (n * 60))
        memory.check(attempt, enforced: true).first.action
      end
    end
    expect(alone).to eq(%w[ALLOW] * 4)
    expect(together).to eq(%w[ALLOW ALLOW ALLOW HOLD])
    expect(watched.found.map(&:pattern).uniq).to eq(["passed_along"])
  ensure
    watched&.close
  end

  it "remembers the past the way the database does" do
    history
    described_class.keep(db, ours(described_class.new(db).call(attacks: false)))
    attempt = Risk::Attempt.build(id: SecureRandom.uuid, operation: "wallet_payment", amount: 100, buyer_id: owner_of(buyer),
                                  at: Time.now)
    stored = Risk::Store.new(Risk::Db.connection).history(attempt).fetch(:buyer)
    expect(stored.map(&:operation)).to eq(["transfer", *(["wallet_payment"] * 6)])
  end

  # An hour at one address: somebody pays every 40 seconds, at the till, on
  # the shop's pages, or adding money to a new account. One card in ten is declined.
  describe "a busy cafe on one Wi-Fi" do
    let(:opening) { Time.utc(2027, 5, 1, 12) }
    let(:cafe) { { merchant_id: SecureRandom.uuid, address_key: "cafe Wi-Fi" } }
    let(:memory) { described_class::Memory.new(buyers: {}, shops: {}) }

    def try(at, outcome: nil, **about)
      given = { operation: "card_payment", amount: 6_50, card_key: SecureRandom.uuid, at:, **cafe, **about }
      memory.check(Risk::Attempt.build(id: SecureRandom.uuid, **given), enforced: true, outcome:).first.action
    end

    def customer(number)
      about = { device_key: "phone #{number}", outcome: ("DECLINED" if (number % 10) == 9) }
      case number % 3
      when 0 then { sale_id: SecureRandom.uuid, **about }
      when 1 then about
      else { operation: "top_up", merchant_id: nil, buyer_id: joined_now, **about }
      end
    end

    def joined_now = SecureRandom.uuid.tap { memory.buyers[it] = opening }

    # Both answers by time: [customers', thief's]. thief: what they do every 15 seconds.
    def an_hour
      steps = (0...90).map { |n| [n * 40, :guest, customer(n)] } + (0...240).map { |n| [(n * 15) + 5, :thief, yield(n)] }
      answers = steps.sort_by(&:first).map { |second, who, about| [who, about, try(opening + second, **about)] }
      answers.partition { |who, *| who == :guest }
    end

    it "serves everybody while one person tries card after card" do
      guests, thief = an_hour { { device_key: "thief", outcome: "DECLINED" } }
      expect(guests.map(&:last).uniq).to eq(["ALLOW"])
      expect(thief.first(5).map(&:last)).to eq(%w[ALLOW ALLOW ALLOW ALLOW BLOCK])
      expect(thief.count { |*, answer| answer == "ALLOW" }).to be <= 40
    end

    it "keeps the counter open and stops a thief who cleans the browser each time" do
      guests, thief = an_hour { |n| { device_key: "fresh #{n}", outcome: "DECLINED" } }
      expect(guests.select { |_, about, _| about[:sale_id] }.map(&:last).uniq).to eq(["ALLOW"])
      expect(thief.count { |*, answer| answer == "ALLOW" }).to be <= 40
    end
  end

  describe "the attacks" do
    let(:now) { Time.utc(2027, 5, 1) }

    def results(watcher: nil)
      memory = described_class::Memory.new(buyers: {}, shops: {}, watcher:)
      Risk::Replay::Attacks.new(memory, everyday(memory)).call.to_h { [it.name, it] }
    end

    def expect_most_stopped(results)
      results.each_value { |result| expect(result.lost.fdiv(result.moved)).to be <= 0.6, "#{result.name}: #{result.to_h}" }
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

    it "stop nearly all of what thieves try, unless they spread out" do
      spread_out = Risk::Replay::Attacks::NAMES.fetch_values(*Risk::Replay::Attacks::SPREAD_OUT)
      caught = results.except("One small purchase with a stolen card", *spread_out)
      expect(caught.size).to eq(Risk::Replay::Attacks::NAMES.size - 6)
      expect_most_stopped(caught)
    end

    it "stop those who spread out too, when somebody watches" do
      watcher = described_class::Watcher.new
      expect_most_stopped(results(watcher:).except("One small purchase with a stolen card"))
    ensure
      watcher&.close
    end
  end
end
