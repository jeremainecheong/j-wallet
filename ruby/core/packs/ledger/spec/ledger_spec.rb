# frozen_string_literal: true

RSpec.describe Ledger, :db do
  def open_account(non_negative: true, currency: "USD")
    Jwallet::Shared::Db.transaction(db) do
      described_class.open_account(db, owner_type: "wallet", owner_id: SecureRandom.uuid, purpose: "available", currency:,
                                       non_negative:)
    end
  end

  def post(entries, currency: "USD")
    Jwallet::Shared::Db.transaction(db) do
      described_class.post(db, kind: "spec", reference_type: "spec", reference_id: SecureRandom.uuid, currency:, entries:)
    end
  end

  let(:source) { open_account(non_negative: false) }
  let(:wallet) { open_account }

  describe ".account_for" do
    def open_for(owner_id, purpose: "pending")
      Ledger.account_for(db, owner_type: "merchant", owner_id:, purpose:, currency: "USD", non_negative: false)
    end

    it "remembers an account only once the transaction that opened it commits" do
      owner = SecureRandom.uuid
      rolled_back = nil
      Jwallet::Shared::Db.transaction(db) do
        rolled_back = open_for(owner)
        raise Sequel::Rollback
      end
      expect(db[Ledger::ACCOUNTS].where(id: rolled_back).count).to eq(0)

      opened = Jwallet::Shared::Db.transaction(db) { open_for(owner) }
      expect(opened).not_to eq(rolled_back)
      expect(db[Ledger::ACCOUNTS].where(id: opened).count).to eq(1)
      expect(Jwallet::Shared::Db.transaction(db) { open_for(owner) }).to eq(opened)
    end

    it "posts to an account that somebody else opened a moment after this transaction began" do
      owner = SecureRandom.uuid
      money = source
      opened = nil
      Jwallet::Shared::Db.transaction(db) do
        db[Ledger::ACCOUNTS].where(id: money).get(:id) # from here on it sees the database as it was
        opened ||= Thread.new { Jwallet::Shared::Db.transaction(db) { open_for(owner, purpose: "spec") } }.value
        entries = [[money, -100], [open_for(owner, purpose: "spec"), 100]]
        described_class.post(db, kind: "spec", reference_type: "spec", reference_id: SecureRandom.uuid, currency: "USD", entries:)
      end
      expect(described_class.balance(db, opened)).to eq(100)
    end

    it "forgets an account opened in a savepoint that rolled back, even when the transaction commits" do
      owner = SecureRandom.uuid
      rolled_back = nil
      Jwallet::Shared::Db.transaction(db) do
        db.transaction(savepoint: true) do
          rolled_back = open_for(owner)
          raise Sequel::Rollback
        end
      end

      opened = Jwallet::Shared::Db.transaction(db) { open_for(owner) }

      expect(opened).not_to eq(rolled_back)
      expect(db[Ledger::ACCOUNTS].where(id: opened).count).to eq(1)
    end
  end

  it "records balanced postings and updates both balances" do
    journal_id = post([[source, -500], [wallet, 500]])
    expect(described_class.balance(db, wallet)).to eq(500)
    expect(described_class.balance(db, source)).to eq(-500)
    expect(journal_sums([journal_id])).to eq([0])
  end

  it "names each line after its journal" do
    journal_id = post([[source, -500], [wallet, 300], [wallet, 200]])
    lines = db[Ledger::POSTINGS].where(journal_id:).order(:id).select_map(%i[id amount])
    expect(lines).to eq([-500, 300, 200].each_with_index.map { |amount, i| ["#{journal_id[0, 32]}000#{i}", amount] })
  end

  it "spreads an account without a floor over shards, and still adds them up" do
    12.times { |i| post([[source, -(i + 1)], [wallet, i + 1]]) }
    shards = db[Ledger::BALANCE_SHARDS].where(ledger_account_id: source).select_map(:amount)
    expect(shards.sum).to eq(-78)
    expect(shards.size).to be > 1
    expect(db[Ledger::BALANCE_SHARDS].where(ledger_account_id: wallet).count).to eq(0)
    expect(described_class.balances(db, [source, wallet])).to eq(source => -78, wallet => 78)
  end

  it "keeps every posting when many threads post to one account without a floor" do
    wallets = Array.new(8) { open_account }
    source # opened before the threads start
    wallets.map { |to| Thread.new { 10.times { post([[source, -3], [to, 3]]) } } }.each(&:join)
    expect(described_class.balance(db, source)).to eq(-240)
    expect(described_class.balances(db, wallets).values).to all(eq(30))
  end

  it "rejects postings that do not sum to zero" do
    expect { post([[source, -500], [wallet, 400]]) }.to raise_error(Ledger::UnbalancedJournal, /sum to -100/)
  end

  it "rejects a journal with one posting or a zero posting" do
    expect { post([[wallet, 0], [source, 0]]) }.to raise_error(Ledger::UnbalancedJournal)
    expect { post([[wallet, 1]]) }.to raise_error(Ledger::UnbalancedJournal)
  end

  it "refuses to take a non-negative account below zero, and writes nothing" do
    post([[source, -100], [wallet, 100]])
    expect { post([[wallet, -101], [source, 101]]) }.to raise_error(Ledger::InsufficientFunds)
    expect(described_class.balance(db, wallet)).to eq(100)
  end

  it "lets an account that may go negative go negative" do
    other = open_account(non_negative: false)
    post([[source, -100], [other, 100]])
    expect(described_class.balance(db, source)).to eq(-100)
  end

  it "rejects accounts in another currency" do
    eur = open_account(currency: "EUR")
    expect { post([[source, -100], [eur, 100]]) }.to raise_error(Ledger::CurrencyMismatch)
  end

  it "rejects unknown accounts" do
    expect { post([[source, -100], [SecureRandom.uuid, 100]]) }.to raise_error(Ledger::UnknownAccount)
  end

  it "must run inside a transaction" do
    expect do
      described_class.post(db, kind: "spec", reference_type: "spec", reference_id: SecureRandom.uuid, currency: "USD",
                               entries: [])
    end
      .to raise_error(ArgumentError, /inside Db.transaction/)
  end

  it "cannot change or delete postings once written (enforced by the database)" do
    journal_id = post([[source, -1], [wallet, 1]])
    postings = db[Ledger::POSTINGS].where(journal_id:)
    expect { postings.update(amount: 2) }.to raise_error(Sequel::DatabaseError, /privilege/)
    expect { postings.delete }.to raise_error(Sequel::DatabaseError, /privilege/)
  end
end
