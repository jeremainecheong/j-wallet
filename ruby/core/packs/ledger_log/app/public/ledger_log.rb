# frozen_string_literal: true

require "securerandom"

# A log of every journal in the ledger that can only grow, in the way
# Certificate Transparency logs are built. It cannot stop someone who controls
# the database from changing the books. It makes that show: each signed
# checkpoint fixes everything before it, and anyone who kept one can have it
# proved that today's log still begins with it.
#
# Payments know nothing of this. bin/ledger-log follows what they commit and
# seals it within seconds. See docs/architecture/0023-the-books-are-sealed.md.
module LedgerLog
  LOGS = Sequel[:ledger_log][:logs]
  ENTRIES = Sequel[:ledger_log][:entries]
  NODES = Sequel[:ledger_log][:nodes]
  CHECKPOINTS = Sequel[:ledger_log][:checkpoints]
  PUBLICATIONS = Sequel[:ledger_log][:publications]
  PROGRESS = Sequel[:ledger_log][:progress]

  class Error < StandardError; end
  # The key is not the one the log was opened with. A log keeps one key for life.
  class KeyChanged < Error; end
  class NotFound < Error; end
  class InvalidRequest < Error; end

  Head = Data.define(:log_id, :origin, :public_key, :reason, :opened_at, :size, :root, :note, :sealed_at)

  module_function

  # Without a key there is no log, and everything else works as it does with one.
  def keeps_log? = !SigningKey.from_env.nil?

  # Puts these journals into the log, those already there left out, and signs
  # the new checkpoint. Returns how many were added.
  def seal(db, journal_ids, key: SigningKey.from_env) = Sealer.new(db, key).seal(journal_ids)

  # Starts a log when there is none. Returns the open one's row.
  def open(db, key: SigningKey.from_env) = current(db) || start_over(db, reason: "The first log.", key:)

  # Starts a new log, which seals every journal again from the beginning. For
  # when the open one cannot go on: the database was restored to an earlier
  # moment, or the key was replaced. Everyone who kept a checkpoint sees that
  # it happened, and the reason, so say what is true.
  def start_over(db, reason:, key: SigningKey.from_env)
    raise InvalidRequest, "a new log needs a reason" if reason.to_s.strip.empty?

    Jwallet::Shared::Db.transaction(db) do
      id = db[LOGS].max(:id).to_i + 1
      row = { id:, origin: "jwallet/books/#{SecureRandom.hex(4)}", public_key: Sequel.blob(key.public_der), reason: }
      db[LOGS].insert(row)
      db[PROGRESS].insert(log_id: id, cursor: Sequel.lit("cluster_logical_timestamp()"), cursor_at: Sequel::CURRENT_TIMESTAMP,
                          walked_to: Feed::START)
      row
    end
  end

  def current(db) = db[LOGS].reverse(:id).first

  # The newest checkpoint of the open log, or nil while nothing is sealed.
  def head(db)
    row = db[CHECKPOINTS].join(LOGS, id: :log_id).reverse(:log_id, :size)
                         .select(:log_id, :origin, :public_key, :reason, :opened_at, :size, :root, :note, :sealed_at).first
    row && Head.new(**row)
  end

  # Logs that ended, newest first: [{origin:, reason: why the next one began, ended_at:}].
  def ended(db)
    db[LOGS].reverse(:id).select(:origin, :reason, :opened_at).all.each_cons(2).map do |later, log|
      { origin: log[:origin], reason: later[:reason], ended_at: later[:opened_at] }
    end
  end

  # The last places a checkpoint of the open log was put, newest first.
  def publications(db, limit: 5)
    log = current(db) or return []
    db[PUBLICATIONS].where(log_id: log[:id]).reverse(:size).limit(limit).all
  end

  # The hashes that show the log's first size entries begin with its first earlier ones.
  def consistency(db, origin:, earlier:, size:)
    log = db[LOGS].first(origin:) or raise NotFound, "no log #{origin}"
    held = db[CHECKPOINTS].where(log_id: log[:id]).max(:size).to_i
    raise InvalidRequest, "that log has #{held} entries" unless earlier.between?(1, size) && size <= held

    Merkle.new(HashStore.new(db, log[:id])).consistency(earlier, size)
  end

  # Does this journal have a posting on an account of one of these owners?
  def touches?(db, journal_id, owner_type, owner_ids)
    Journals.read(db, [journal_id]).any? do |_, postings|
      postings.any? { it[:owner_type] == owner_type && owner_ids.include?(it[:owner_id]) }
    end
  end

  # What proves that journals are in the log, in the order given. Those not
  # sealed yet are left out. The block is given each posting and says whether
  # it may be shown; the others are given as hashes.
  def proofs(db, journal_ids, &) = Proof.for(db, journal_ids, &)
end
