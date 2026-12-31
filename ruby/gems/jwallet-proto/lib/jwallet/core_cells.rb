# frozen_string_literal: true

require "digest"
require "grpc"

module Jwallet
  module CoreStub
    # A stub that stands for one service in every cell (docs/architecture/0036).
    # It has the service's methods, and sends each call to the right cell. The
    # router is in the caller, so there is no router that could fail for everybody.
    #
    #   CORE_CELLS="a=core-a:50051 b=core-b:50051 c=core-c:50051"
    #
    # How it knows: an id says in which cell it was made. If the thing is
    # somewhere else, core answers "wrong_cell" with the name, and that is
    # remembered. Calls without an id go to the first cell, which is also the one
    # from before there were cells.
    #
    # A cell in trouble gets no more than its share of the caller: AT_ONCE calls
    # at most wait for it, and after a few failures in a row none do, but for one
    # in a while that finds out whether it is back. Only then are its shops looked
    # for in other cells, by GUESTS calls at most, so that they do not crowd out the
    # customers there. A cell that is merely busy is no reason to make the others busy too.
    class Cells
      # What decides, in this order. Money leaves a wallet, so its cell comes first.
      WALLET = %w[wallet_id from_wallet_id].freeze
      OTHER = %w[order_id merchant_id payment_id refund_id owner_id buyer_id id].freeze

      class << self
        def configured(env = ENV) = env.fetch("CORE_CELLS", "").split.to_h { it.split("=", 2) }

        # The same three digits as Jwallet::Shared::Ids.mark.
        def mark(cell) = Digest::SHA256.hexdigest("cell:#{cell}")[0, 3]

        # One for each cell, shared by the stubs of all services: a cell is down for all of them.
        def gates(names)
          LOCK.synchronize { names.to_h { [it, (@gates ||= {})[it] ||= Gate.new(it)] } }
        end
      end
      LOCK = Mutex.new
      REMEMBERED = 50_000
      # A shop may move while it is looked for, but not this often.
      HOPS = 3

      # Waiting is all that helps.
      class Full < GRPC::Unavailable; end

      # stubs: {cell name => gRPC stub}, the first cell first.
      def initialize(service, stubs, gates: Cells.gates(stubs.keys))
        @stubs = stubs
        @gates = gates
        @moved = {}
        @marks = stubs.keys.to_h { [Cells.mark(it), it] }
        @repeatable = CoreStub.repeatable(service)
        service.rpc_descs.each_key do |name|
          method = GRPC::GenericService.underscore(name.to_s).to_sym
          define_singleton_method(method) { |request, **options| route(name.to_s, method, request, options) }
        end
      end

      private

      def route(name, method, request, options)
        id, only_there = subject(request)
        cell = home(id)
        follow(id, @moved[id] || cell, method, request, options)
      rescue Full
        raise
      rescue GRPC::Unavailable => e
        # The shop may have moved, and any cell can find out. A wallet never does.
        raise if only_there || answered?(e) || !@repeatable.include?(name)

        elsewhere(id, @moved[id] || cell, method, request, options) or raise
      end

      def follow(id, cell, method, request, options, **)
        hops = 0
        begin
          call(cell, method, request, options, **)
        rescue GRPC::FailedPrecondition => e
          right = right_cell(e)
          raise unless right && right != cell && (hops += 1) <= HOPS

          remember(id, cell = right)
          retry
        end
      end

      def right_cell(error)
        name = error.metadata["cell"] if error.metadata["error-code"] == "wrong_cell"
        name if @stubs.key?(name)
      end

      def remember(id, cell)
        LOCK.synchronize do
          @moved = {} if @moved.size >= REMEMBERED
          # A new hash each time: whoever reads needs no lock. Shops seldom move.
          @moved = home(id) == cell ? @moved.except(id) : @moved.merge(id => cell)
        end
      end

      # [the id that says where to ask, whether no other cell can answer]
      def subject(request)
        WALLET.each { |field| id = value(request, field) and return [id, true] }
        OTHER.each { |field| id = value(request, field) and return [id, false] }
        [nil, true]
      end

      def home(id) = (made(id) if id) || @stubs.keys.first

      def value(request, field)
        id = request[field] if request.class.descriptor.lookup(field)
        id if id.is_a?(String) && !id.empty?
      end

      def made(id) = (@marks[id[15, 3].downcase] if id.length == 36 && id[14] == "8")

      # The first cell that answers and does not say that it cannot know either.
      def elsewhere(id, failed, method, request, options)
        (@stubs.keys - [failed]).each do |cell|
          return follow(id, cell, method, request, options, guest: true)
        rescue GRPC::Unavailable, GRPC::NotFound, GRPC::FailedPrecondition => e
          raise if e.is_a?(GRPC::FailedPrecondition) && !right_cell(e)
        end
        nil
      end

      def call(cell, method, request, options, guest: false)
        @gates.fetch(cell).through(guest:) { @stubs.fetch(cell).public_send(method, request, **options) }
      end

      # Core gave this answer itself, so the cell works.
      def answered?(error) = Gate.answered?(error)

      # How many calls may wait for one cell, and whether any should.
      class Gate
        # Less than the caller's threads, or one cell can hold them all.
        AT_ONCE = Integer(ENV.fetch("CELL_CALLS_AT_ONCE", "16"))
        GUESTS = 2
        FAILURES = 5
        ASK_EVERY = 1.0
        SILENT = [GRPC::Unavailable, GRPC::DeadlineExceeded].freeze
        # Core's own ways to say that its database is gone.
        DOWN = %w[database_unavailable].freeze

        def self.answered?(error)
          code = error.metadata["error-code"].to_s
          !code.empty? && !DOWN.include?(code)
        end

        def initialize(name, at_once: AT_ONCE, clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) })
          @name = name
          @at_once = at_once
          @clock = clock
          @lock = Mutex.new
          @running = @guests = 0
          @failures = 0
          @ask_at = 0
        end

        def through(guest: false)
          enter(guest)
          begin
            yield.tap { worked }
          rescue *SILENT => e
            Gate.answered?(e) ? worked : failed
            raise
          rescue GRPC::BadStatus
            worked
            raise
          ensure
            @lock.synchronize { guest ? @guests -= 1 : @running -= 1 }
          end
        end

        private

        def enter(guest)
          @lock.synchronize do
            turn_away("is not answering") if @failures >= FAILURES && @clock.call < @ask_at
            turn_away("has too many calls waiting", Full) if guest ? @guests >= GUESTS : @running >= @at_once
            # This one finds out, and the others wait for what it says.
            @ask_at = @clock.call + ASK_EVERY if @failures >= FAILURES
            guest ? @guests += 1 : @running += 1
          end
        end

        def turn_away(why, kind = GRPC::Unavailable) = raise(kind.new("cell #{@name} #{why}, retry with the same idempotency key"))
        def worked = @lock.synchronize { @failures = 0 }

        def failed
          @lock.synchronize do
            @failures += 1
            @ask_at = @clock.call + ASK_EVERY if @failures >= FAILURES
          end
        end
      end
    end
  end
end
