# frozen_string_literal: true

RSpec.describe Savings, :db do
  let(:wallet) { new_wallet(balance: 10_000) }
  let(:pot) { create }

  def key = SecureRandom.uuid

  def create(name: "Lisbon", goal: nil, target_on: nil, first: nil, wallet_id: wallet, key: self.key)
    described_class.create(db, actor: "spec", key:, wallet_id:, name:, goal:, target_on:, first: first && usd(first))
  end

  def move(amount, pot_id: pot, out: false, key: self.key)
    described_class.move(db, actor: "spec", key:, wallet_id: wallet, pot_id:, amount: usd(amount), out:)
  end

  def find(pot_id = pot, wallet_id: wallet) = described_class.find!(db, wallet_id:, pot_id:)
  def saved(pot_id = pot) = find(pot_id)[:balance]
  def events = db[Sequel[:integration][:outbox]].where(partition_key: wallet, event_type: "wallet.pot.goal_reached").count

  def owe(amount)
    Jwallet::Shared::Db.transaction(db) do
      entries, short = Wallet::Owed.take_back(db, Wallet.find!(db, wallet), balance_of(wallet) + amount)
      Ledger.post(db, kind: "bank_topup_return", reference_type: "spec", reference_id: key, currency: "USD",
                      entries: [*entries, [Ledger.platform_account(db, "test_funding", "USD"), -entries.sum(&:last)]])
      expect(short).to eq(amount)
    end
  end

  it "opens a pot with a first amount, once per key" do
    same = key
    ids = Array.new(2) { create(first: 2_500, goal: 50_000, target_on: (Date.today + 90).iso8601, key: same) }
    expect(ids.uniq.size).to eq(1)
    expect(find(ids.first)).to include(name: "Lisbon", balance: 2_500, goal: 50_000, status: "OPEN")
    expect(balance_of(wallet)).to eq(7_500)
  end

  it "moves money in and out, and says so in the wallet's history" do
    move(3_000)
    move(1_000, out: true)
    expect([saved, balance_of(wallet)]).to eq([2_000, 8_000])
    entries = Wallet.activity(db, wallet_id: wallet).entries.first(2)
    expect(entries.map { [it.kind, it.amount.amount_minor, it.pot_name] })
      .to eq([[:pot_withdrawal, 1_000, "Lisbon"], [:pot_deposit, -3_000, "Lisbon"]])
    moves, cursor = described_class.moves(db, pot_id: pot, limit: 1)
    expect(moves.map { it[:amount] }).to eq([-1_000])
    older, last = described_class.moves(db, pot_id: pot, limit: 1, cursor:)
    expect([older.map { it[:amount] }, last]).to eq([[3_000], nil])
    expect(journal_sums(db[Savings::MOVES].where(pot_id: pot).select_map(:journal_id)).uniq).to eq([0])
  end

  it "never moves more than there is, and keeps a refusal final" do
    same = key
    expect { move(10_001, key: same) }.to raise_error(Ledger::InsufficientFunds)
    Wallet.fund_for_test(db, actor: "spec", key:, wallet_id: wallet, amount: usd(5_000))
    expect { move(10_001, key: same) }.to raise_error(Ledger::InsufficientFunds)
    expect { move(1, out: true) }.to raise_error(Ledger::InsufficientFunds)
    expect([saved, balance_of(wallet)]).to eq([0, 15_000])
  end

  it "holds up when many moves race for the same money" do
    pot
    results = race(8) { move(3_000) }
    expect(results.map(&:class).tally).to eq(Hash => 3, Ledger::InsufficientFunds => 5)
    expect([saved, balance_of(wallet)]).to eq([9_000, 1_000])
  end

  it "keeps other people's pots out of reach" do
    other = new_wallet(balance: 1_000)
    expect { described_class.find!(db, wallet_id: other, pot_id: pot) }.to raise_error(Savings::NotFound)
    expect { described_class.move(db, actor: "spec", key:, wallet_id: other, pot_id: pot, amount: usd(1), out: true) }
      .to raise_error(Savings::NotFound)
    expect { find("nonsense") }.to raise_error(Savings::NotFound)
  end

  it "checks names, goals and dates, and stops at twenty pots" do
    [{ name: "  " }, { name: "x" * 41 }, { goal: -5 }, { target_on: "soon" }, { target_on: "2020-01-01" }].each do |bad|
      expect { create(**bad) }.to raise_error(Savings::InvalidRequest)
    end
    Savings::MAX_POTS.times { |n| create(name: "Pot #{n}") }
    expect { create }.to raise_error(Savings::TooMany)
  end

  it "celebrates a goal once, and again only for a higher one" do
    id = create(goal: 2_000)
    move(2_000, pot_id: id)
    move(500, pot_id: id, out: true)
    move(500, pot_id: id)
    expect(events).to eq(1)

    described_class.update(db, wallet_id: wallet, pot_id: id, name: "Lisbon in May", goal: 3_000)
    expect(find(id)).to include(name: "Lisbon in May", goal_reached_at: nil)
    move(1_000, pot_id: id)
    expect(events).to eq(2)
  end

  it "gives everything back when a pot is closed, and closes it once" do
    move(4_000)
    Savings::RoundUps.set(db, wallet_id: wallet, pot_id: pot, multiple: 1)
    2.times { described_class.close(db, actor: "spec", key:, wallet_id: wallet, pot_id: pot) }
    expect(balance_of(wallet)).to eq(10_000)
    expect(described_class.overview(db, wallet_id: wallet)).to have_attributes(pots: [], total: 0, round_ups: nil)
    expect { move(100) }.to raise_error(Savings::Closed)
  end

  describe "money that is not free to set aside" do
    it "refuses while the wallet owes, and pays the debt from what comes back" do
      move(4_000)
      owe(1_500)
      Wallet.fund_for_test(db, actor: "spec", key:, wallet_id: wallet, amount: usd(100))
      expect { move(50) }.to raise_error(Identity::LimitExceeded) { |e| expect(e.code).to eq("money_owed") }

      described_class.close(db, actor: "spec", key:, wallet_id: wallet, pot_id: pot)
      expect(Wallet::Owed.amount(db, wallet)).to eq(0)
      expect(balance_of(wallet)).to eq(2_600)
    end

    it "leaves alone what a bank top-up has only advanced" do
      wallet_id = wallet
      allow(Wallet::Limits).to receive(:held_and_owed).and_return([8_000, 0])
      expect { move(2_001) }.to raise_error(Identity::LimitExceeded, /save up to USD 20\.00/)
      move(2_000)
      expect(balance_of(wallet_id)).to eq(8_000)
    end

    it "counts pots towards what a wallet may hold" do
      move(9_000)
      expect(Wallet::Limits.holdings(db, Wallet.find!(db, wallet))).to eq(10_000)
    end
  end
end
