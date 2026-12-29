# frozen_string_literal: true

RSpec.describe Schedules, :db do
  let(:wallet) { new_wallet(balance: 10_000) }
  let(:friend) { new_wallet }
  let(:pot) { Savings.create(db, actor: "spec", key:, wallet_id: wallet, name: "Lisbon") }

  def key = SecureRandom.uuid

  def plan(amount: 2_500, every: "MONTH", first_on: Date.today, key: self.key, **to)
    to = { to_wallet_id: friend } if to.empty?
    described_class.create(db, actor: "spec", key:, wallet_id: wallet, amount: usd(amount), every:, first_on: first_on.iso8601,
                               time_zone: "UTC", note: "  Rent  share ", **to)
  end

  # Moves its next date to a while ago, or ahead.
  def due(id, hours_ago = 1)
    db[Schedules::TABLE].where(id:).update(next_at: Sequel.lit("now() - ?::INTERVAL", "#{hours_ago} hours"), retry_at: nil)
  end

  def run(id) = described_class::Run.new(db).call(id)
  def find(id) = described_class.find!(db, wallet_id: wallet, schedule_id: id)
  def runs(id) = db[Schedules::RUNS].where(schedule_id: id).order(:due_on).select_map(%i[status amount note why])
  def events(type) = db[Sequel[:integration][:outbox]].where(partition_key: wallet, event_type: "wallet.schedule.#{type}").count

  def change(id, change, **) = described_class.change(db, wallet_id: wallet, schedule_id: id, change:, **)

  it "plans a payment once per key and pays it once per date" do
    same = key
    ids = Array.new(2) { plan(key: same) }
    expect(ids.uniq.size).to eq(1)
    due(ids.first)
    results = Array.new(4) { Thread.new { run(ids.first) } }.map(&:value)
    expect(results.tally).to eq(done: 1, nil => 3)
    expect([balance_of(wallet), balance_of(friend)]).to eq([7_500, 2_500])
    expect(find(ids.first)).to include(next_on: Date.today >> 1, note: "Rent share", misses: 0)
    expect(runs(ids.first)).to eq([["DONE", 2_500, "Rent share", nil]])
  end

  it "says what a planned payment was for, to both people" do
    id = plan
    due(id)
    run(id)
    [wallet, friend].each do |wallet_id|
      expect(Wallet.activity(db, wallet_id:).entries.first).to have_attributes(note: "Rent share", planned: true)
    end
  end

  it "saves into a pot, and is over once the pot is closed" do
    id = plan(every: "WEEK", pot_id: pot)
    due(id)
    expect(run(id)).to eq(:done)
    expect(Savings.find!(db, wallet_id: wallet, pot_id: pot)[:balance]).to eq(2_500)
    Savings.close(db, actor: "spec", key:, wallet_id: wallet, pot_id: pot)
    due(id)
    expect(run(id)).to eq(:ended)
    expect(described_class.list(db, wallet_id: wallet)).to be_empty
    expect(balance_of(wallet)).to eq(10_000)
  end

  it "tries for a day when money is short, then misses the date and says so" do
    id = plan(amount: 10_001, every: "WEEK")
    due(id)
    expect(run(id)).to eq(:retrying)
    described_class.run_due(db)
    expect([runs(id), find(id)[:misses]]).to eq([[], 0])
    due(id, 25)
    expect(run(id)).to eq(:missed)
    expect(find(id)).to include(next_on: Date.today + 7, misses: 1, status: "ACTIVE", missed_why: Schedules::Run::SHORT)
    expect(events("missed")).to eq(1)
    expect([balance_of(wallet), balance_of(friend)]).to eq([10_000, 0])
  end

  it "goes through later the same day once there is money" do
    id = plan(amount: 12_000, every: "ONCE")
    due(id)
    run(id)
    Wallet.fund_for_test(db, actor: "spec", key:, wallet_id: wallet, amount: usd(5_000))
    due(id, 3)
    expect(run(id)).to eq(:done)
    expect(find(id)).to include(status: "ENDED", next_on: nil, missed_why: nil)
  end

  it "pauses after three misses in a row, and resumes with a clean slate" do
    id = plan(amount: 99_999, every: "WEEK")
    3.times do |week|
      db[Schedules::TABLE].where(id:).update(next_on: Date.today - 20 + week)
      due(id, 25)
      run(id)
    end
    expect(find(id)).to include(status: "PAUSED", misses: 3)
    due(id)
    expect(run(id)).to be_nil
    2.times { change(id, "RESUME") }
    expect(find(id)).to include(status: "ACTIVE", misses: 0, next_on: Date.today + 7)
  end

  it "skips one date however often that is asked" do
    id = plan(every: "WEEK", first_on: Date.today + 1)
    2.times { change(id, "SKIP", skip_on: (Date.today + 1).iso8601) }
    expect(find(id)[:next_on]).to eq(Date.today + 8)
    expect(runs(id).map(&:first)).to eq(["SKIPPED"])
    change(id, "STOP")
    change(id, "STOP")
    expect { change(id, "RESUME") }.to raise_error(described_class::InvalidRequest)
  end

  it "changes the amount from the next date on" do
    id = plan
    described_class.update(db, wallet_id: wallet, schedule_id: id, amount_minor: 1_000, note: "")
    due(id)
    run(id)
    expect(balance_of(friend)).to eq(1_000)
  end

  it "tells an owner a day ahead that money is short, once for each date" do
    short = plan(amount: 10_001)
    fine = plan(amount: 100)
    later = plan(amount: 10_001)
    db[Schedules::TABLE].where(id: [short, fine]).update(next_at: Sequel.lit("now() + INTERVAL '20 hours'"))
    db[Schedules::TABLE].where(id: later).update(next_at: Sequel.lit("now() + INTERVAL '30 hours'"))
    2.times { described_class.warn_short(db) }
    expect(events("short")).to eq(1)
  end

  it "asks for a person or a pot, dates that make sense and an amount" do
    [{ to_wallet_id: wallet }, { to_wallet_id: friend, pot_id: pot }, { to_wallet_id: friend, first_on: Date.today - 3 },
     { to_wallet_id: friend, amount: 0 }, { to_wallet_id: friend, every: "DAY" },
     { to_wallet_id: friend, until_on: (Date.today - 1).iso8601 }, { pot_id: SecureRandom.uuid }].each do |bad|
      expect { plan(**bad) }.to raise_error(described_class::InvalidRequest), bad.inspect
    end
    expect { described_class.find!(db, wallet_id: friend, schedule_id: plan) }.to raise_error(described_class::NotFound)
  end
end
