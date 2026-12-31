# frozen_string_literal: true

RSpec.describe LedgerLog, :db do
  let(:key) { LedgerLog::SigningKey.new("k" * 32) }
  let(:follower) { LedgerLog::Follower.new(db, feed_db: -> { Jwallet::Shared::Db.connect(max_connections: 1) }, key:) }

  before { LedgerLog.start_over(db, reason: "A spec began.", key:) } # rubocop:disable RSpec/DescribedClass

  def transfer(amount = 500)
    Jwallet::Shared::Db.transaction(db) do
      from, to = %w[stripe_pending fee_revenue].map { Ledger.platform_account(db, it, "USD") }
      Ledger.post(db, kind: "log_spec", reference_type: "spec", reference_id: SecureRandom.uuid, currency: "USD",
                      entries: { from => -amount, to => amount })
    end
  end

  def seal(*ids) = LedgerLog.seal(db, ids.flatten, key:)

  it "seals a journal once and signs how far the log is" do
    ids = Array.new(3) { transfer }
    expect(seal(ids)).to eq(3)
    expect(seal(ids)).to eq(0)
    head = described_class.head(db)
    text, signature = head.note.split("\n\n")
    raw = signature.split.last.unpack1("m0")

    expect(text).to eq("#{head.origin}\n3\n#{[head.root].pack('m0')}")
    expect(OpenSSL::PKey.read(head.public_key).verify("SHA256", raw[4..], "#{text}\n")).to be(true)
  end

  it "proves that an entry is in the log and hides what it is not asked to show" do
    ids = Array.new(5) { transfer }
    seal(ids)
    head, (proof, *) = described_class.proofs(db, [ids[2]]) { it[:amount].negative? }
    hashes = proof.parts.map { it.digest || OpenSSL::Digest::SHA256.digest(it.salt + it.text) }

    expect(proof.parts.map { it.text&.lines&.first }).to contain_exactly("jwallet-journal-v1\n", "jwallet-posting-v1\n", nil)
    expect(climb(LedgerLog::Merkle.leaf(hashes.join), proof.index, proof.size, proof.path)).to eq(head.root)
  end

  it "seals the same journal once when two processes try at the same time" do
    ids = Array.new(4) { transfer }
    expect(race(4) { seal(ids) }.sum).to eq(4)
    expect(db[LedgerLog::ENTRIES].where(journal_id: ids, log_id: described_class.current(db)[:id]).count).to eq(4)
  end

  it "refuses to sign with another key" do
    other = LedgerLog::SigningKey.new("x" * 32)
    expect { described_class.seal(db, [transfer], key: other) }.to raise_error(LedgerLog::KeyChanged)
  end

  it "says which logs ended, and why" do
    before = described_class.current(db)
    described_class.start_over(db, reason: "The database was restored to yesterday.", key:)
    expect(described_class.ended(db).first).to include(origin: before[:origin], reason: "The database was restored to yesterday.")
  end

  it "cannot be changed or shortened with core's own rights" do
    seal(transfer)
    [LedgerLog::ENTRIES, LedgerLog::NODES, LedgerLog::CHECKPOINTS, LedgerLog::LOGS].each do |table|
      expect { db[table].delete }.to raise_error(Sequel::DatabaseError, /privilege/)
      expect { db[table].update(log_id: 1) }.to raise_error(Sequel::DatabaseError, /privilege/)
    end
  end

  # What a device does: RFC 9162, section 2.1.3.2.
  def climb(hash, index, size, path)
    last = size - 1
    path.each do |beside|
      if index.odd? || index == last
        hash = LedgerLog::Merkle.parent(beside, hash)
        index, last = [index, last].map { it >> 1 } until index.odd? || index.zero?
      else
        hash = LedgerLog::Merkle.parent(hash, beside)
      end
      index >>= 1
      last >>= 1
    end
    hash
  end

  describe LedgerLog::Follower do
    it "seals what was there before, then what is committed while it runs" do
      old = transfer
      thread = Thread.new { follower.run }
      eventually { expect(sealed?(old)).to be(true) }
      fresh = Array.new(3) { transfer }
      eventually { expect(fresh).to all(satisfy { sealed?(it) }) }
    ensure
      follower.stop
      thread.join
    end

    it "goes on from where it was, and seals what was committed meanwhile" do
      follower.catch_up
      missed = transfer
      thread = Thread.new { follower.run }
      eventually { expect(sealed?(missed)).to be(true) }
    ensure
      follower.stop
      thread.join
    end

    # On Kubernetes the database user of a process lasts an hour, and the stream cannot outlive it.
    it "goes on as the new user when the database login is replaced, and leaves nothing out" do
      follower.catch_up
      users = []
      allow(Jwallet::Shared::DbLogin).to receive(:current?).and_wrap_original do |_, _db, conn|
        users << conn.backend_pid
        users.size > 2 # the first two times the stream asks, its login was replaced
      end
      thread = Thread.new { follower.run }
      ids = [transfer]
      eventually(within: 40) do
        ids << transfer
        expect(users.size).to be > 2
      end
      ids << transfer
      eventually { expect(ids).to all(satisfy { sealed?(it) }) }
      expect(users.first(3).uniq.size).to eq(3)
    ensure
      follower.stop
      thread.join
    end

    it "walks through everything when it was away too long" do
      follower.catch_up
      missed = transfer
      db[LedgerLog::PROGRESS].where(log_id: LedgerLog.current(db)[:id]).update(cursor: 1, cursor_at: Time.now - 86_400)
      follower.run
      follower.catch_up
      expect(sealed?(missed)).to be(true)
    end

    def sealed?(id) = db[LedgerLog::ENTRIES].where(journal_id: id, log_id: LedgerLog.current(db)[:id]).any?

    def eventually(within: 15)
      deadline = Time.now + within
      begin
        yield
      rescue RSpec::Expectations::ExpectationNotMetError
        raise if Time.now > deadline

        sleep 0.1
        retry
      end
    end
  end
end
