# frozen_string_literal: true

# How the feed starts, goes on and starts over, with the topic played by the
# test. The real Kafka is in test/reports/drill.sh.
RSpec.describe Reports::Analytics::Feed, :db do
  before do
    skip "CLICKHOUSE_URL is not set" unless clickhouse
    allow(Reports::Analytics::Topic).to receive(:new).and_return(topic)
    allow(Reports::Analytics::Topic).to receive(:keep_filled)
    allow(topic).to receive(:read) do
      feed.stop if sent.size <= 1
      step = sent.shift || [[], {}]
      step.respond_to?(:call) ? step.call : step
    end
  end

  let(:epochs) { Reports::Analytics::Epoch }
  let(:shop) { new_merchant(fee_bps: 290) }
  let(:buyer) { new_wallet(balance: 1_000_000) }
  let(:feed) { described_class.new(db, client: clickhouse, brokers: "nowhere", log: ClickhouseHelpers::QUIET) }
  # What each read of the topic gives. The feed stops when there is no more.
  let(:sent) { [] }
  let(:topic) { instance_double(Reports::Analytics::Topic, open: nil, close: nil, ends: { 0 => 7 }, partitions: [0]) }

  def newest = epochs.newest(db)
  def store = Reports::Analytics::Store.new(clickhouse, newest[:epoch])

  def journals
    db[Ledger::POSTINGS].join(Ledger::ACCOUNTS, id: :ledger_account_id).where(owner_id: shop).distinct.select_map(:journal_id)
  end

  def written
    clickhouse.rows("SELECT count() AS n FROM #{store.table(:events)} FINAL WHERE merchant_id = {shop:UUID}", { shop: }).first[:n]
  end

  def sell
    order_id = new_order(shop, 20_00)
    Payments.pay_with_wallet(db, actor: "spec", key: SecureRandom.uuid, order_id:, wallet_id: buyer)
  end

  def start
    feed.start_over("spec")
    newest[:epoch]
  end

  it "reads from where the topic ended when the epoch began, and remembers how far it got" do
    epoch = start
    sell
    sent << [journals, { 0 => [9, "1700000000000000000.0000000000"] }]
    feed.run
    expect(topic).to have_received(:open).with({ 0 => 7 })
    expect(written).to eq(1)
    expect(epochs.positions(db, epoch)).to eq(0 => 9)
    expect(epochs.resolved(db, epoch)).to start_with("1700000000000000000")
  end

  it "never goes back when messages come again" do
    epoch = start
    expect(epochs.reach(db, epoch, { 0 => [20, "1700000000000000005"] })).to be(true)
    expect(epochs.reach(db, epoch, { 0 => [12, "1700000000000000001"] })).to be(true)
    expect(epochs.positions(db, epoch)).to eq(0 => 20)
    expect(epochs.resolved(db, epoch)).to start_with("1700000000000000005")
  end

  it "does not say it has read what it could not write" do
    epoch = start
    sell
    sent << [journals, { 0 => [9, "1700000000000000000"] }]
    allow(clickhouse).to receive(:insert).and_raise(Reports::Analytics::Client::Failed, "gone")
    expect { feed.run }.to raise_error(Reports::Analytics::Client::Failed)
    expect(epochs.positions(db, epoch)).to eq(0 => 7)
    expect(epochs.resolved(db, epoch)).to be_nil
  end

  it "starts over when messages are gone from the topic" do
    epoch = start
    sent << -> { raise Reports::Analytics::Topic::Gap, "messages are gone" } << [[], {}]
    feed.run
    expect(newest[:epoch]).to be > epoch
    expect(newest[:reason]).to eq("messages are gone")
    expect(store).to be_there
  end

  it "starts over, and does not go on with empty tables, when ClickHouse has lost them" do
    epoch = start
    clickhouse.run("DROP DATABASE jwallet_reports_#{epoch} SYNC")
    feed.run
    expect(newest[:epoch]).to be > epoch
    expect(newest[:reason]).to include("lost its tables")
  end

  it "makes way when another start has taken over" do
    start
    another = lambda do
      epochs.start(db, { 0 => 30 }, reason: "another") { Reports::Analytics::Store.new(clickhouse, it).create }
      [[], { 0 => [8, nil] }]
    end
    sent.push(another, [[], {}])
    feed.run
    expect(topic).to have_received(:read).once
    expect(epochs.positions(db, newest[:epoch])).to eq(0 => 30)
  end

  it "starts over after an older version, and leaves a newer one alone" do
    epoch = start
    db[epochs::EPOCHS].update(version: Reports::Analytics::VERSION - 1)
    feed.run
    expect(newest).to include(version: Reports::Analytics::VERSION)
    expect(newest[:epoch]).to be > epoch

    db[epochs::EPOCHS].update(version: Reports::Analytics::VERSION + 1)
    expect { described_class.new(db, client: clickhouse, brokers: "nowhere", log: ClickhouseHelpers::QUIET).run }.not_to(change do
      newest
    end)
  end

  it "puts a changefeed back from where the last one had got to" do
    epoch = start
    epochs.reach(db, epoch, { 0 => [8, "1700000000000000005"] })
    feed.run
    expect(Reports::Analytics::Topic).to have_received(:keep_filled).with(db, a_string_starting_with("1700000000000000005"))
  end
end
