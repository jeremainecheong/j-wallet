# frozen_string_literal: true

module Ledger
  # Which of an account's shards the big books of this process write to (Ledger.book). Each transaction that
  # is under way has one to itself, and the next gets one that worked before.
  # Whoever collides with another process loses the shard and draws a new one,
  # so after a few payments every lane of every core has its own, and nobody
  # had to agree on it.
  class ShardPool
    def initialize(size)
      @size = size
      @lock = Mutex.new
      @taken = []
      @good = []
    end

    # Takes a shard until db's transaction ends.
    def take(db)
      shard = @lock.synchronize { (@good.pop || draw).tap { @taken << it } }
      db.after_commit { give_back(shard, good: true) }
      db.after_rollback { give_back(shard, good: false) }
      shard
    end

    private

    def draw
      free = (0...@size).to_a - @taken
      free.sample || rand(@size)
    end

    def give_back(shard, good:)
      @lock.synchronize do
        @taken.delete_at(@taken.index(shard))
        @good << shard if good && !@good.include?(shard)
      end
    end
  end
end
