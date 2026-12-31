# frozen_string_literal: true

require "jwallet/core/wallet_service"

# Finding things in a wallet's activity, and its months as statements.
RSpec.describe Wallet, :db do
  def v1 = Jwallet::Core::V1
  def service = Jwallet::Core::WalletService.new(db:)
  def key = SecureRandom.uuid

  let(:merchant) { new_merchant }
  let(:alice) { new_wallet(balance: 100_000) }
  let(:bob) { new_wallet }

  def pay(amount, reference: "", item: nil)
    order_id = Orders.create(db, actor: "spec", key:, merchant_id: merchant, intent: "CAPTURE", amount: usd(amount),
                                 merchant_reference: reference).fetch("id")
    if item
      db[Orders::LINES].insert(order_id:, position: 0, merchant_id: merchant, kind: "SALE", name: item, quantity: 1, amount:,
                               created_at: Time.now)
    end
    Payments.pay_with_wallet(db, actor: "spec", key:, order_id:, wallet_id: alice)
    order_id
  end

  def send_money(amount)
    described_class.transfer(db, actor: "spec", key:, from_wallet_id: alice, to_wallet_id: bob, amount: usd(amount))
  end

  def find(limit: 20, cursor: nil, **) = described_class.activity(db, wallet_id: alice, limit:, cursor:, **)
  def amounts(**) = find(**).entries.map { it.amount.amount_minor }

  # Money from Bob (or to him) in the past. Postings cannot be moved in time, so they are written there.
  def happened(amount, at)
    journal_id = db[Sequel[:ledger][:journals]].returning(:id).insert(kind: "test_funding", reference_type: "spec",
                                                                      reference_id: key, created_at: at).first[:id]
    { alice => amount, bob => -amount }.each do |wallet_id, moved|
      account = described_class.find!(db, wallet_id)[:ledger_account_id]
      db[Sequel[:ledger][:postings]].insert(journal_id:, ledger_account_id: account, amount: moved, currency: "USD",
                                            created_at: at)
      db[Ledger::BALANCES].where(ledger_account_id: account).update(amount: Sequel[:amount] + moved)
    end
  end

  describe "searching" do
    before do
      pay(1_850, reference: "INV-1042")
      pay(123_450 / 100, item: "Flat white, large")
      send_money(50_00)
    end

    it "finds by shop, reference, what was bought, kind and amount, whatever the order of the words" do
      expect(amounts(words: "spec shop")).to eq([-1_234, -1_850])
      expect(amounts(words: "1042 SPEC")).to eq([-1_850])
      expect(amounts(words: "flat white")).to eq([-1_234])
      expect(amounts(words: "$12.34")).to eq([-1_234])
      expect(amounts(words: "1,000.00")).to eq([100_000])
      expect(amounts(words: "sent")).to eq([-5_000])
      expect(amounts(words: "nothing like it")).to eq([])
      expect { find(words: "x" * 101) }.to raise_error(described_class::InvalidRequest)
    end

    it "narrows by kind and by time, and pages through what it found" do
      expect(amounts(kinds: %i[order_payment])).to eq([-1_234, -1_850])
      expect(amounts(from: Time.now + 60)).to eq([])
      expect(amounts(before: Time.now - 3_600)).to eq([])
      first = find(limit: 1, kinds: %i[order_payment])
      expect(first.next_cursor).not_to be_nil
      second = find(limit: 1, kinds: %i[order_payment], cursor: first.next_cursor)
      expect([second.entries.first.amount.amount_minor, second.next_cursor]).to eq([-1_850, nil])
    end

    it "stops after so many movements and says where it got to" do
      stub_const("Wallet::Search::STEPS", [1, 1])
      page = find(kinds: %i[test_funds])
      expect([page.entries, page.next_cursor.nil?]).to eq([[], false])
      expect(find(kinds: %i[test_funds], cursor: page.next_cursor).entries.size).to eq(1)
    end

    it "answers over gRPC" do
      request = v1::ListActivityRequest.new(wallet_id: alice, search: " flat ", kinds: [:ACTIVITY_KIND_ORDER_PAYMENT],
                                            from: Google::Protobuf::Timestamp.new(seconds: Time.now.to_i - 600))
      expect(service.list_activity(request, nil).entries.map { it.amount.amount_minor }).to eq([-1_234])
    end
  end

  describe "statements" do
    let(:alice) { new_wallet }
    let(:bob) { new_wallet(balance: 1_000_00) }
    let(:last_month) { (Date.today << 1).then { Time.utc(it.year, it.month, 10, 12) } }

    before do
      db[described_class::WALLETS].where(id: alice).update(created_at: last_month)
      happened(1_000_00, last_month)
      happened(-30_00, last_month + 60)
    end

    it "works each month back from today's balance, pots apart" do
      pay(20_00)
      pot = Savings.create(db, actor: "spec", key:, wallet_id: alice, name: "Lisbon")
      Savings.move(db, actor: "spec", key:, wallet_id: alice, pot_id: pot, amount: usd(100_00))
      this, before = described_class::Statements.list(db, wallet_id: alice, time_zone: "UTC")
      expect(before).to have_attributes(month: last_month.strftime("%Y-%m"), opening: 0, money_in: 1_000_00, money_out: 30_00,
                                        closing: 970_00, saved: 0)
      expect(this).to have_attributes(opening: 970_00, money_in: 0, money_out: 120_00, closing: 850_00, saved: 100_00)
      expect(balance_of(alice)).to eq(850_00)
      lines = find(from: before.starts_at, before: before.ends_at).entries
      expect(lines.sum { it.amount.amount_minor }).to eq(before.closing - before.opening)
    end

    it "starts with the month the wallet opened, where its owner is" do
      request = v1::ListStatementsRequest.new(wallet_id: alice, time_zone: "Asia/Singapore")
      months = service.list_statements(request, nil).months
      there = Time.now.utc + (8 * 3_600) # on the last evening of a month it is the next one there
      expect(months.size).to eq((there.year * 12) + there.month - (last_month.year * 12) - last_month.month + 1)
      expect(Time.at(months.last.starts_at.seconds).utc).to eq(Time.utc(last_month.year, last_month.month, 1) - (8 * 3_600))
      expect(months.last.closing).to eq(v1::Money.new(amount_minor: 970_00, currency: "USD"))
      request.time_zone = "Mars/Base"
      expect { service.list_statements(request, nil) }.to raise_error(GRPC::InvalidArgument)
    end
  end
end
