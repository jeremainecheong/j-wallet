# frozen_string_literal: true

# How ClickHouse and the ledger are put together. That both give the same
# figures for every kind of money is checked after each example of reports_spec.
RSpec.describe Reports::Analytics, :db do
  let(:shop) { new_merchant(fee_bps: 290) }
  let(:buyer) { new_wallet(balance: 1_000_000) }
  let(:today) { Reports.calendar(db, shop)[:today] }
  let(:store) { fill_clickhouse(shop) }

  before { skip "CLICKHOUSE_URL is not set" unless clickhouse }

  def sell(amount) = new_order(shop, amount).tap { pay(it) }
  def pay(order_id) = Payments.pay_with_wallet(db, actor: "spec", key: SecureRandom.uuid, order_id:, wallet_id: buyer)

  def refund(order_id, amount)
    Refunds.create_for_order(db, actor: "spec", key: SecureRandom.uuid, order_id:, amount: usd(amount))
  end

  def report(**) = Reports.sales(db, merchant_id: shop, from: today - 1, to: today, **)

  def journals
    db[Ledger::POSTINGS].join(Ledger::ACCOUNTS, id: :ledger_account_id).where(owner_id: shop).distinct.select_map(:journal_id)
  end

  def rows(ids) = described_class::Rows.of_journals(db, ids, made: described_class::Epoch.now(db).to_i)
  def count(table) = clickhouse.rows("SELECT count() AS n FROM #{store.table(table)} FINAL").first[:n]
  def loads = db[Sequel[:reports][:loads]].where(merchant_id: shop)

  it "takes what ClickHouse has not heard of yet from the ledger" do
    order = sell(100_00)
    store
    sell(20_00)
    refund(order, 30_00)
    expect(from_clickhouse { report }).to eq(report)
    expect(report[:totals]).to include(sales: 120_00, refunds: 30_00)
    expect(from_clickhouse { Reports.statement(db, merchant_id: shop, from: today, to: today) })
      .to eq(Reports.statement(db, merchant_id: shop, from: today, to: today))
  end

  it "counts a sale once while it is both in ClickHouse and in the part asked of the ledger" do
    store
    sell(20_00)
    # The rows are written before the position is, so for a moment they are ahead of it.
    store.write(rows(journals))
    expect(from_clickhouse { report }[:totals]).to include(orders: 1, sales: 20_00)
    caught_up(store.epoch)
    expect(from_clickhouse { report }[:totals]).to include(orders: 1, sales: 20_00)
  end

  it "makes one row of journals that come twice, in another order or beside the loader" do
    first = sell(20_00)
    refund(first, 5_00)
    store
    before = %i[events items changes].map { count(it) }
    journals.shuffle.each { store.write(rows([it])) }
    store.write(rows(journals))
    caught_up(store.epoch)
    expect(%i[events items changes].map { count(it) }).to eq(before)
    expect(from_clickhouse { report }).to eq(report)
  end

  it "makes the other parts of an order's payment again with each of them" do
    other = db[Ledger::JOURNALS].where(id: journals)
    order = sell(20_00)
    refund(order, 5_00)
    refund(order, 7_00)
    refunds = db[Refunds::TABLE].where(order_id: order).select_map(:journal_id)
    made = rows([refunds.first])[:events].lines.map { JSON.parse(it)["journal_id"] }
    expect(made).to include(*refunds, *other.where(reference_type: "payments.payment").select_map(:id))
  end

  it "keeps what shops call their items out of the SQL" do
    names = ["Rob'); DROP TABLE x; --", "back\\slash", "tab\tand\nline", "{shop:UUID}", "Größe 👟"]
    store
    lines = names.map { { kind: "SALE", name: it, quantity: 1, unit_amount: 1_00, amount: 1_00, tax: 0 } }
    order = Orders.create(db, actor: "spec", key: SecureRandom.uuid, merchant_id: shop, intent: "CAPTURE", amount: usd(5_00),
                              lines:)["id"]
    pay(order)
    expect(from_clickhouse { report }[:items].map { it[:name] }).to match_array(names)
    store.write(rows(journals))
    caught_up(store.epoch)
    expect(from_clickhouse { report }).to eq(report)
  end

  describe "when ClickHouse cannot be believed" do
    let(:heard) { [] }

    let(:loader) { described_class::Loader.new(db, client: clickhouse, log: ClickhouseHelpers::QUIET) }

    # Only this shop, by the loader of shops whose reports are read, or by the one of all others.
    def load_waiting(read:)
      others = db[Sequel[:onboarding][:merchants]].exclude(id: shop).select_map(:id)
      described_class::Loader.new(db, client: clickhouse, log: ClickhouseHelpers::QUIET, read:).call(skip: others)
    end

    def auditor = described_class::Audit.new(db, client: clickhouse, log: ClickhouseHelpers::QUIET, grace: 0)

    # Makes one row of a table wrong.
    def spoil(table, wrong)
      name = store.table(table)
      clickhouse.run("INSERT INTO #{name} SELECT * REPLACE (#{wrong}, made + 1 AS made) FROM #{name} FINAL LIMIT 1")
    end

    before do
      sell(20_00)
      store
      described_class.client = clickhouse.with(seconds: 2)
      described_class.observer = Object.new.tap { |ear| ear.define_singleton_method(:answered) { |*said| said } }
      allow(described_class.observer).to receive(:answered) { |*said| heard << said }
    end

    after do
      described_class.client = nil
      described_class.observer = described_class::Silent
      described_class.instance_variable_set(:@rests_until, 0.0)
    end

    it "answers from the ledger while the feed is behind, the shop is not loaded or another version is in use" do
      expect(report[:totals]).to include(sales: 20_00)
      late = db[Sequel[:reports][:positions]].where(epoch: store.epoch)
      late.update(resolved: Sequel.lit("resolved - 180e9"))
      expect(report[:totals]).to include(sales: 20_00)
      caught_up(store.epoch)
      loads.delete
      expect(report[:totals]).to include(sales: 20_00)
      db[Sequel[:reports][:epochs]].update(version: 0)
      expect(report[:totals]).to include(sales: 20_00)
      expect(heard).to eq([["clickhouse"], *([%w[ledger behind]] * 3)])
    end

    it "answers from the ledger when it is gone, and does not keep knocking" do
      described_class.client = described_class::Client.new("http://localhost:1", seconds: 1)
      2.times { expect(report[:totals]).to include(sales: 20_00) }
      expect(heard).to eq([%w[ledger failed], %w[ledger resting]])
    end

    it "answers from the ledger when a statement would not add up" do
      clickhouse.run("INSERT INTO #{store.table(:changes)} SELECT * REPLACE (change + 1 AS change, made + 1 AS made) " \
                     "FROM #{store.table(:changes)} LIMIT 1")
      expect(Reports.statement(db, merchant_id: shop, from: today, to: today)[:closing]).to eq(20_00 - 58)
      expect(heard).to eq([%w[ledger differs]])
    end

    it "lets nobody load a shop, or read it, before its wrong rows are gone" do
      audit = auditor
      spoil(:events, "net + 1 AS net")
      waited = 0
      allow(audit).to receive(:sleep) do
        waited += 1
        [true, false].each { load_waiting(read: it) }
        expect(count(:events)).to eq(1)
        expect(report[:totals]).to include(sales: 20_00)
        # Another process that checks at the same time must leave it alone.
        auditor.call
        raise "killed" if waited == 1
      end
      expect { audit.call }.to raise_error("killed")
      expect(heard).to eq([%w[ledger behind]])
      expect(count(:events)).to eq(1)

      loads.update(checked_at: Sequel.lit("now() - INTERVAL '11 minutes'"))
      audit.call
      expect(waited).to eq(2)
      expect(count(:events)).to eq(0)
    end

    it "loads a shop at once when somebody asks for its report, and otherwise when there is time" do
      loads.delete
      expect(load_waiting(read: true)).to eq(0)
      report
      expect(load_waiting(read: false)).to eq(0)
      expect(load_waiting(read: true)).to eq(1)
      loads.delete
      db[Sequel[:reports][:shops]].where(merchant_id: shop).update(read_at: Sequel.lit("now() - INTERVAL '2 days'"))
      expect(load_waiting(read: false)).to eq(1)
    end

    it "loads the others when one shop cannot be loaded" do
      loads.delete
      report
      broken = new_merchant
      first = { merchant_id: broken, time_zone: "UTC", version: 0, read_at: Sequel.lit("now() + INTERVAL '1 minute'") }
      db[Sequel[:reports][:shops]].insert(first)
      loader = described_class::Loader.new(db, client: clickhouse, log: ClickhouseHelpers::QUIET, read: true)
      allow(loader).to receive(:load).and_call_original
      allow(loader).to receive(:load).with(anything, broken).and_raise("broken")
      others = db[Sequel[:onboarding][:merchants]].exclude(id: [shop, broken]).select_map(:id)
      expect { loader.call(skip: others) }.to raise_error("broken")
      expect(loads.select_map(:merchant_id)).to eq([shop])
    end

    it "does not take a shop that was read before it was emptied" do
      spoil(:events, "net + 1 AS net")
      auditor.call
      # One that had read the shop before it was emptied comes too late.
      before = (described_class::Epoch.now(db).to_i - 60_000_000_000).to_s
      allow(described_class::Epoch).to receive(:now).and_return(before)
      loader.load(store, shop)
      expect(loads.get(:through)).to be_negative
      allow(described_class::Epoch).to receive(:now).and_call_original
      loader.load(store, shop)
      caught_up(store.epoch)
      expect(from_clickhouse { report }[:totals]).to include(sales: 20_00)
    end

    it "finds a shop that is off by a cent, or has a row too many, and loads it again" do
      audit = auditor
      expect(audit.call).to be_empty
      { events: "net + 1 AS net", changes: "generateUUIDv4() AS journal_id",
        items: "amount - 1 AS amount" }.each do |table, wrong|
        spoil(table, wrong)
        expect(audit.call).to eq([shop])
        expect(loads.get(:through)).to be_negative
        sell(1_00)
        loader.load(store, shop)
        caught_up(store.epoch)
        expect(audit.call).to be_empty
        expect(from_clickhouse { report }).to eq(report)
        described_class.client = clickhouse
      end
    end
  end
end
