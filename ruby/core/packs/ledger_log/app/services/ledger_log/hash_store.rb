# frozen_string_literal: true

module LedgerLog
  # The stored hashes of one log, read 256 at a time, and those of a batch that
  # is about to be written.
  class HashStore
    # What an index names and nobody has: the log is damaged, or was asked
    # about entries it does not hold.
    class Missing < StandardError; end

    def initialize(db, log_id)
      @db = db
      @log_id = log_id
      @tiles = {}
      @added = {}
    end

    def get(level, index)
      @added[[level, index]] || tile(level, index / Merkle::WIDTH)[index] or
        raise Missing, "log #{@log_id} has no hash #{index} at level #{level}"
    end

    def add(level, index, hash) = @added[[level, index]] = hash

    private

    def tile(level, number)
      @tiles[[level, number]] ||= begin
        first = number * Merkle::WIDTH
        within = { log_id: @log_id, idx: first...(first + Merkle::WIDTH) }
        rows = level.zero? ? @db[ENTRIES].where(within) : @db[NODES].where(level:, **within)
        rows.select_hash(:idx, level.zero? ? :leaf : :hash)
      end
    end
  end
end
