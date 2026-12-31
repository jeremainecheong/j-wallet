# frozen_string_literal: true

require "socket"

module Placement
  # Keeps another cell's trouble over there. Every use of its database goes
  # through here, and none may wait for long:
  #
  # - A cell that hangs is worse than one that is gone, because everybody who
  #   asks it something waits with it. After LIMIT seconds the connection is
  #   cut from this side, which ends the wait whatever the other side does.
  # - After a few such failures in a row nobody asks any more (a circuit
  #   breaker): they are told at once. One thread keeps trying, and when the
  #   database answers again, so does everybody else.
  #
  # The third wall: SEATS requests at most have to do with one other cell at a
  # time, and the next is turned away at once. A cell that is only slow never
  # looks broken, and whoever calls us lets no more than 16 requests wait here.
  # Without seats, those who need the slow cell would take all 16. They get half.
  class Reach
    # A cell's database does not answer. It says nothing about what became of
    # the request: whoever hears it repeats it, with its key.
    class Unreachable < Sequel::DatabaseDisconnectError; end

    # The mover sets more, because it copies shops.
    LIMIT = Float(ENV.fetch("CELL_LIMIT_SECONDS", "3"))
    # The wait from the other side. When this process freezes in the middle of a transaction, it cannot cut anything, and
    # what it has locked over there would stay locked. So that database gives up on a transaction nobody goes on with.
    LET_GO = "SET idle_in_transaction_session_timeout = #{(LIMIT / 3 * 1_000).round}".freeze
    FAILURES = 3
    ASK_EVERY = 0.5
    SEATS = Integer(ENV.fetch("CELL_SEATS", "8"))
    LOST = [Sequel::DatabaseDisconnectError, Sequel::DatabaseConnectionError].freeze

    # In front of a Sequel database's connections.
    module Guard
      attr_accessor :reach

      def synchronize(server = nil)
        return super if Thread.current[reach.key] # inside a transaction

        reach.through do
          super(server) do |connection|
            Thread.current[reach.key] = true
            reach.no_longer_than(connection) { yield connection }
          ensure
            Thread.current[reach.key] = nil
          end
        end
      end

      # The pool asks a connection that was idle for a while whether it is still good.
      def valid_connection?(connection) = reach.no_longer_than(connection, 1) { super }
    end

    class << self
      # Runs the block as one request. The seats it takes are free again when it ends.
      # Work that nobody waits for, such as the mover's, takes none.
      def request
        taken = Thread.current[:cell_seats] = []
        yield
      ensure
        Thread.current[:cell_seats] = nil
        taken.each(&:stand_up)
      end

      # Puts a guard in front of a database, for the cell of that name.
      def guard(db, name)
        db.extend(Guard)
        db.reach = new(name) { probe(db) }
        db
      end

      # A connection of its own, so that it needs none from the pool.
      def probe(db)
        connection = db.connect(:default)
        socket = Socket.for_fd(connection.socket).tap { it.autoclose = false }
        connection.send_query("SELECT 1")
        socket.wait_readable(1) ? connection.get_last_result.ntuples == 1 : false
      rescue PG::Error, Sequel::Error, SystemCallError
        false
      ensure
        connection&.close
      end
    end

    attr_reader :key

    def initialize(name, watch: Watch, clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }, &probe)
      @name = name
      @key = :"cell_connection_#{object_id}"
      @watch = watch
      @clock = clock
      @probe = probe
      @lock = Mutex.new
      @failures = @seated = 0
    end

    def open? = !@down

    # Runs the block unless the cell is known to be down, and notes how it went.
    def through
      raise Unreachable, "cell #{@name} does not answer" if @down

      sit_down
      result = yield
      @failures = 0
      result
    rescue *LOST => e
      failed
      raise e.is_a?(Unreachable) ? e : Unreachable.new("cell #{@name} does not answer: #{e.message.lines.first&.strip}")
    rescue Sequel::PoolTimeout
      # Everybody is waiting there already. Whether it is down they will find out.
      raise Unreachable, "cell #{@name} has too many waiting for it"
    end

    def stand_up = @lock.synchronize { @seated -= 1 }

    def no_longer_than(connection, seconds = LIMIT, &) = @watch.over(connection, seconds, &)

    private

    def sit_down
      seats = Thread.current[:cell_seats]
      return if seats.nil? || seats.include?(self)

      @lock.synchronize do
        raise Unreachable, "cell #{@name} has too many waiting for it" if @seated >= SEATS

        @seated += 1
      end
      seats << self
    end

    def failed
      @lock.synchronize do
        next if (@failures += 1) < FAILURES || @down

        @down = true
        Thread.new { ask_until_it_answers }
      end
    end

    def ask_until_it_answers
      sleep(ASK_EVERY) until @probe.call
      @lock.synchronize do
        @failures = 0
        @down = false
      end
    end

    # One thread that cuts the connections whose time is up. Cutting is closing
    # the socket in both directions: whoever waits on it wakes with an error.
    module Watch
      # An entry is itself and no other, even if two say the same.
      @running = {}.compare_by_identity
      @lock = Mutex.new

      class << self
        def over(connection, seconds)
          entry = [connection.socket, now + seconds]
          @lock.synchronize do
            @running[entry] = true
            @thread = Thread.new { look } unless @thread&.alive?
          end
          yield
        ensure
          # Under the lock, so nobody cuts a connection that is back in the pool.
          @lock.synchronize { @running.delete(entry) } if entry
        end

        private

        def look
          loop do
            sleep(0.1)
            @lock.synchronize do
              late = @running.keys.select { |_, deadline| deadline < now }
              late.each { |entry| cut(entry.first) && @running.delete(entry) }
            end
          end
        end

        def cut(socket)
          BasicSocket.for_fd(socket).tap { it.autoclose = false }.shutdown
          true
        rescue SystemCallError, IOError
          true # it is closed already
        end

        def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      end
    end
  end
end
