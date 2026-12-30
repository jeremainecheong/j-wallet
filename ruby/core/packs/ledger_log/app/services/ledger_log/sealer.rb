# frozen_string_literal: true

require "securerandom"

module LedgerLog
  # Adds a batch of journals to the end of the log.
  #
  # Reading and hashing happen before the transaction, which touches only the
  # log's own tables, so nothing here ever makes a payment wait. Two sealers at
  # once take turns on the progress row, and the keys on (log_id, idx) and
  # (journal_id, log_id) refuse a second entry in either sense.
  class Sealer
    def initialize(db, key)
      @db = db
      @key = key or raise Error, "set #{SigningKey::ENV_NAME} to keep a log"
    end

    def seal(journal_ids)
      log = LedgerLog.open(@db, key: @key)
      raise KeyChanged, "log #{log[:origin]} was opened with another key" unless log[:public_key] == @key.public_der

      new = journal_ids.uniq - sealed(log, journal_ids)
      rows = Journals.read(@db, new).map { |journal, postings| row(journal, postings) }
      return 0 if rows.empty?

      Jwallet::Shared::Db.transaction(@db) { append(log, rows) }
    end

    private

    def row(journal, postings)
      salt = SecureRandom.bytes(32)
      { journal_id: journal[:id], salt: Sequel.blob(salt), leaf: Sequel.blob(Entry.new(journal, postings, salt).leaf) }
    end

    def sealed(log, ids) = @db[ENTRIES].where(journal_id: ids, log_id: log[:id]).select_map(:journal_id)

    def append(log, rows)
      @db[PROGRESS].where(log_id: log[:id]).for_update.first!
      rows = without(sealed(log, rows.map { it[:journal_id] }), rows)
      return 0 if rows.empty?

      size = @db[CHECKPOINTS].where(log_id: log[:id]).max(:size).to_i
      root = write(log, rows, size)
      sign(log, size + rows.size, root)
      rows.size
    end

    # Writes the entries and the hashes above them. Returns the new root.
    def write(log, rows, size)
      store = HashStore.new(@db, log[:id])
      entries = rows.each_with_index.map { |row, i| { log_id: log[:id], idx: size + i, **row } }
      entries.each { store.add(0, it[:idx], it[:leaf]) }
      tree = Merkle.new(store)
      nodes = full_subtrees(tree, store, size, size + rows.size)
      @db[ENTRIES].multi_insert(entries)
      @db[NODES].multi_insert(nodes.map { it.merge(log_id: log[:id]) })
      tree.root(size + rows.size)
    end

    def without(ids, rows)
      ids = ids.to_set
      rows.reject { ids.include?(it[:journal_id]) }
    end

    # The stretches of 256, 65,536, ... entries that this batch filled up.
    def full_subtrees(tree, store, before, after)
      (1..).each_with_object([]) do |level, nodes|
        width = Merkle::WIDTH**level
        return nodes if after < width

        ((before / width)...(after / width)).each do |idx|
          hash = Sequel.blob(tree.join(level * Merkle::HEIGHT, idx))
          store.add(level, idx, hash)
          nodes << { level:, idx:, hash: }
        end
      end
    end

    def sign(log, size, root)
      @db[CHECKPOINTS].insert(log_id: log[:id], size:, root: Sequel.blob(root), note: @key.checkpoint(log[:origin], size, root))
    end
  end
end
