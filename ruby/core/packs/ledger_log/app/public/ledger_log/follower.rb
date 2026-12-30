# frozen_string_literal: true

module LedgerLog
  # The sealing process: follows what payments commit and seals it in batches,
  # a second or so later. Between batches it walks through all journals by id,
  # which seals what was there before the log and, once a day, whatever the
  # stream missed.
  #
  # It may be stopped anywhere. A journal sent twice is sealed once.
  class Follower
    BATCH = 500
    WALK_PAGE = 1000
    WALK_EVERY = 86_400
    # How long a batch waits for more to come.
    PATIENCE = 0.5
    WAITING = 10_000
    # The database keeps four hours of what changed (gc.ttlseconds).
    MOST_AWAY = 3 * 3600

    # feed_db: a function that gives a connection of its own for the stream.
    # each_round: called between batches, for what else the process does.
    def initialize(db, feed_db:, key: SigningKey.from_env, on_sealed: ->(_count) {}, each_round: -> {})
      @db = db
      @feed_db = feed_db
      @key = key
      @on_sealed = on_sealed
      @each_round = each_round
      @stop = false
    end

    def stop = @stop = true

    # Until stopped, or until something fails: run it again then.
    def run
      @log = LedgerLog.open(@db, key: @key)
      @walked = false
      raise Feed::TooOld if Time.now - progress.get(:cursor_at) > MOST_AWAY

      stream = listen(progress.get(Sequel.cast(:cursor, String)))
      round(stream) until @stop || another_log?
    rescue Feed::TooOld
      skip_ahead
    ensure
      @reader&.kill&.join
    end

    # Seals everything there is, without the stream: for a finished history (the demo).
    def catch_up
      @log = LedgerLog.open(@db, key: @key)
      @walked = false
      walk until @walked
    end

    private

    def progress = @db[PROGRESS].where(log_id: @log[:id])
    def another_log? = LedgerLog.current(@db)&.fetch(:origin) != @log[:origin]

    # The stream is read on a thread of its own, so a slow batch does not hold
    # up the database that sends it, until WAITING messages wait.
    def listen(cursor)
      messages = SizedQueue.new(WAITING)
      @reader = Thread.new do
        Feed.new(@feed_db.call).follow(cursor) { messages << it }
        messages << [:broken, IOError.new("the stream ended")]
      rescue StandardError => e
        messages << [:broken, e]
      end
      messages
    end

    def round(stream)
      ids, cursor = batch(stream)
      seal(ids)
      progress.update(cursor: Sequel.cast(cursor, :decimal), cursor_at: Time.at(0, cursor.to_i, :nsec)) if cursor
      walk if ids.size < BATCH
      @each_round.call
    end

    # [ids, the last resolved moment that they cover]
    def batch(stream)
      ids = []
      cursor = nil
      deadline = now + (@walked ? PATIENCE : 0)
      while ids.size < BATCH && (kind, value = stream.pop(timeout: [deadline - now, 0].max))
        raise value if kind == :broken

        kind == :journal ? ids << value : cursor = value
      end
      [ids, cursor]
    end

    def walk
      at = progress.first!
      return walk_again?(at) unless at[:walked_to]

      ids = @db[Ledger::JOURNALS].where { id > at[:walked_to] }.order(:id).limit(WALK_PAGE).select_map(:id)
      seal(ids)
      @walked = ids.size < WALK_PAGE
      progress.update(@walked ? { walked_to: nil, walked_at: Sequel::CURRENT_TIMESTAMP } : { walked_to: ids.last })
    end

    def walk_again?(progress_row)
      @walked = Time.now - progress_row[:walked_at] < WALK_EVERY
      progress.update(walked_to: Feed::START) unless @walked
    end

    # The process was away for longer than the database remembers. The walk
    # finds what was committed meanwhile.
    def skip_ahead
      progress.update(cursor: Sequel.lit("cluster_logical_timestamp()"), cursor_at: Sequel::CURRENT_TIMESTAMP, walked_to: Feed::START)
    end

    def seal(ids)
      count = ids.empty? ? 0 : LedgerLog.seal(@db, ids, key: @key)
      @on_sealed.call(count) if count.positive?
    end

    def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end
end
