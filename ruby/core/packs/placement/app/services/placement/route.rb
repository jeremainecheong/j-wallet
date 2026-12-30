# frozen_string_literal: true

module Placement
  # Finds the cluster a shop lives on and runs a block there. While a shop is
  # between two clusters the request waits here, holding no connection, so a
  # customer sees a slower payment and not an error.
  class Route
    WAIT = 6.0      # seconds, inside edge_api's deadline of 8
    PAUSE = 0.02
    # A switch takes well under a second. One that takes this long has lost
    # its mover, and whoever is waiting undoes it.
    OVERDUE = 1.5
    MISSING = [Orders::NotFound, Payments::NotFound, Merchants::NotFound, Funds::NotFound].freeze
    MERCHANTS = Sequel[:onboarding][:merchants]

    # Where an id was last found: a guess that saves a try. Bounded.
    module Seen
      MAX = 50_000
      @where = {}
      @lock = Mutex.new

      module_function

      def [](id) = @lock.synchronize { @where[id] }

      def []=(id, cluster)
        @lock.synchronize do
          @where.clear if @where.size >= MAX
          cluster.home? ? @where.delete(id) : @where[id] = cluster.name
        end
      end
    end

    # One of merchant_id:, order_id:, payment_id: or refund_id:.
    def initialize(home, **id)
      @home = home
      (@kind, @id), = id.to_a
    end

    def write(&) = Clusters.alone? ? yield(Clusters.all(@home).first) : until_settled { try_each(&) }

    def read
      return yield(Clusters.all(@home).first) if Clusters.alone?

      until_settled do
        cluster = candidates.find { lives_on?(it) }
        next yield(cluster || Clusters.all(@home).first) if cluster || !known?

        raise Merchants::Elsewhere, @id
      end
    end

    private

    def until_settled
      started = clock
      begin
        yield
      rescue Merchants::Elsewhere
        waited = clock - started
        raise Moving if waited > WAIT

        undo_overdue if waited > OVERDUE
        sleep(PAUSE)
        retry
      end
    end

    def try_each
      failures = candidates.map do |cluster|
        result = yield(cluster)
        Seen[@id] = cluster
        return result
      rescue Merchants::Elsewhere, *MISSING => e
        e
      end
      raise failures.grep(Merchants::Elsewhere).first || failures.first
    end

    # The likeliest first.
    def candidates
      guess = Seen[@id]
      Clusters.all(@home).partition { it.name == guess }.flatten
    end

    def lives_on?(cluster) = cluster.db[MERCHANTS].where(id: merchant_id(cluster.db)).get(:lives_here)
    def known? = Clusters.all(@home).any? { merchant_id(it.db) }

    def merchant_id(db)
      return unless Jwallet::Shared::Ids.uuid?(@id)
      return @id if @kind == :merchant_id

      order_id = case @kind
                 when :payment_id then db[Payments::TABLE].where(id: @id).select(:order_id)
                 when :refund_id then db[Refunds::TABLE].where(id: @id).select(:order_id)
                 else @id
                 end
      db[Orders::TABLE].where(id: order_id).get(:merchant_id)
    end

    def undo_overdue
      merchant = Clusters.all(@home).filter_map { merchant_id(it.db) }.first or return
      Gate.new(@home, merchant).undo
    end

    def clock = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end
end
