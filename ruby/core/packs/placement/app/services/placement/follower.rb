# frozen_string_literal: true

require "json"

module Placement
  # Keeps a shop's copy up to date from the other cluster's changefeed.
  #
  # The feed says from time to time that everything up to a moment has been
  # sent. Only then are the changes up to that moment written, in one
  # transaction with the moment itself. So the copy is always whole, a
  # follower that stops goes on exactly where the copy is, and nothing is
  # written twice.
  #
  # One thread listens and one writes. When writing is slower than the feed, the
  # next transaction takes everything that came meanwhile, and catches up.
  #
  # Only the side where the shop lives is followed, one direction at a time,
  # so nothing goes round in circles and rows need no mark of where they came from.
  class Follower
    IDLE_SAVE = 1.0 # seconds between moments saved when nothing about the shop changed
    HEARTBEAT = "50ms"
    MAX_WAITING = 100_000 # changes held in memory before the feed is left waiting
    # Seconds between writes while no switch is near. Every write costs about as much as a payment, however
    # little is in it, and home gets these for a shop that left because home had too much to do.
    CALM = 2.0

    attr_reader :error, :rows
    # Whether to write at once whatever comes, which a switch needs, or to save the copy's database the work.
    attr_accessor :hurry

    def initialize(source, copy, part:)
      @source = source
      @copy = copy
      @part = part
      @tables = Catalog.part(part)
      @by_name = @tables.to_h { [it.name.split(".").last, it] }
      @buffer = []
      @applying = Monitor.new
      @lock = Mutex.new
      @moved = ConditionVariable.new
      @heard = ConditionVariable.new
      @saved_at = 0
      @rows = 0
      @writing = 0.0
      @hurry = true
    end

    # Seconds spent writing, for finding out what holds a copy up.
    def writing = @writing.round(1)

    def start
      @through = @saved = @copy.through(@part) or raise "import the shop first"
      @reached = @through
      @threads = [method(:listen), method(:write)].map { |job| Thread.new { run(job) } }
      self
    end

    # Ends the feed. What was not written yet is dropped and read again later.
    def stop
      @stopping = true
      @connection&.cancel
      wake
      @threads&.each { it.join(5) || it.kill }
    end

    # Both or neither: when one ends, so does the other.
    def alive? = @threads&.all?(&:alive?) || false

    # Seconds the copy is behind, on the source's clock.
    def behind = clock(@source) - (@lock.synchronize { @through }.to_f / 1e9)

    # Waits until the copy has everything up to a moment. False when it takes too long.
    def wait_for(moment, timeout)
      deadline = now + timeout
      goal = moment.to_r
      @lock.synchronize do
        while @through.to_r < goal
          left = deadline - now
          return false if left <= 0 || !alive?

          @moved.wait(@lock, [left, 0.1].min)
        end
      end
      true
    end

    # Runs the block while the copy stands still, with the moment it stands at.
    def paused
      @applying.synchronize do
        save(@through)
        yield @through
      end
    end

    private

    def run(job)
      job.call
    rescue Overtaken, PG::Error, Sequel::Error, Jwallet::Shared::Db::RetriesExhausted => e
      @error = e unless @stopping
    ensure
      @stopping = true
      wake
    end

    def wake = @lock.synchronize { [@moved, @heard].each(&:broadcast) }

    def listen
      db = Jwallet::Shared::Db.connect(@source.url, max_connections: 1)
      db.synchronize do |connection|
        @connection = connection
        connection.send_query(feed)
        connection.set_single_row_mode
        while !@stopping && (result = connection.get_result)
          result.check
          result.each { |row| take(row["table"], row["key"], row["value"]) }
          result.clear
        end
      end
    ensure
      db&.disconnect
    end

    def feed
      "CREATE CHANGEFEED FOR TABLE #{@tables.map(&:name).join(', ')} WITH cursor = '#{@through}', initial_scan = 'no', " \
        "resolved = '#{HEARTBEAT}', min_checkpoint_frequency = '#{HEARTBEAT}', mvcc_timestamp, envelope = wrapped, " \
        "schema_change_policy = 'stop'"
    end

    def take(table, key, value)
      value = JSON.parse(PG::Connection.unescape_bytea(value))
      if table
        change = [value["mvcc_timestamp"], @by_name.fetch(table), JSON.parse(PG::Connection.unescape_bytea(key)),
                  value["after"]]
      end
      @lock.synchronize do
        next hear(change) if change

        @reached = value["resolved"] || value.dig("__crdb__", "resolved")
        @heard.signal
        @moved.wait(@lock, 1) while @buffer.size > MAX_WAITING && !@stopping
      end
    end

    # A feed that had to start again inside the database may send changes a second time, the older ones
    # first. What is written already must not be written over with what it was before.
    def hear(change)
      @buffer << change if change.first.to_r > @through.to_r
    end

    def write
      until @stopping
        @applying.synchronize { catch_up(*heard) }
        rest until hurry || rested? || @stopping
        @lock.synchronize { @heard.wait(@lock, 1) if @reached == @through }
      end
    end

    def rest = sleep(0.05)
    def rested? = now - @saved_at > CALM

    # The latest moment the feed is complete up to, and the changes until then.
    def heard
      @lock.synchronize do
        ready, @buffer = @buffer.partition { |at, *| at.to_r <= @reached.to_r }
        [@reached, ready]
      end
    end

    def catch_up(moment, ready)
      changes = mine(ready)
      if changes.any? then save(moment, changes)
      elsif now - @saved_at > IDLE_SAVE then save(moment)
      end
      @lock.synchronize do
        @through = moment
        @moved.broadcast
      end
    end

    def save(moment, changes = {})
      return if moment.to_r <= @saved.to_r

      started = now
      @copy.apply(@part, from: @saved, through: moment, changes:)
      @writing += now - started
      @rows += changes.values.sum { it[:written].size }
      @saved = moment
      @saved_at = now
    end

    # What belongs to this shop, the newest version of each row.
    def mine(ready)
      newest = ready.sort_by { |at, *| at.to_r }.to_h { |_, table, key, row| [[table, key], row] }
      whose = Whose.new(@copy, newest)
      newest.each_with_object({}) do |((table, key), row), changes|
        next unless row.nil? || whose.shops?(table, row)

        change = changes[table.name] ||= { written: [], deleted: [] }
        row ? change[:written] << row : change[:deleted] << key
      end
    end

    def clock(cluster) = cluster.db.get(Clusters::NOW).to_f / 1e9
    def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end
end
