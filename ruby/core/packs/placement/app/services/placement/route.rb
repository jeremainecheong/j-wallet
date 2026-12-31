# frozen_string_literal: true

module Placement
  # Finds the cluster a shop lives on and runs a block there. While a shop is
  # between two clusters the request waits here, holding no connection, so a
  # customer sees a slower payment and not an error.
  class Route
    WAIT = 6.0 # seconds, inside edge_api's deadline of 8
    PAUSE = 0.02
    # A switch takes well under a second. One that takes this long has lost
    # its mover, and whoever is waiting undoes it.
    OVERDUE = 1.5
    # Whether something happened there is not known. It cannot also happen on
    # another cluster, because at most one is open for a shop.
    SILENT = Reach::Unreachable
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
          # Home is where anybody looks first, unless the id says otherwise.
          cluster.home? && !Clusters.cells? ? @where.delete(id) : @where[id] = cluster.name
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
        silent = nil
        cluster = candidates.find do |one|
          lives_on?(one)
        rescue SILENT => e
          silent = e
          nil
        end
        if cluster
          Seen[@id] = cluster
          redirect(cluster)
          next yield(cluster)
        end
        raise silent if silent
        next yield(Clusters.own(@home)) unless known?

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
        redirect(cluster) { sure_it_lives_on(cluster) }
        result = cluster.home? ? yield(cluster) : Jwallet::Shared::Ids.made_in(cluster.mark) { yield(cluster) }
        Seen[@id] = cluster
        return result
      rescue Merchants::Elsewhere, SILENT, *MISSING => e
        e
      end
      # A cluster that is silent may be the right one, so nobody can say "not found" or "moving".
      raise failures.grep(SILENT).first || failures.grep(Merchants::Elsewhere).first || failures.first
    end

    # Between cells whoever asks about a shop is sent to the cell where it lives, and goes there directly
    # from then on. So the cell it left has nothing to do with it any more, and need not even be up.
    # The block makes sure that it lives there.
    def redirect(cluster)
      return if cluster.home? || @kind != :merchant_id || !Clusters.cells?

      yield if block_given?
      Seen[@id] = cluster
      raise WrongCell, cluster.name
    end

    def sure_it_lives_on(cluster)
      lives = lives_on?(cluster)
      raise Merchants::NotFound, @id if lives.nil?
      raise Merchants::Elsewhere, @id unless lives
    end

    # The likeliest first: where the shop was last found, then here if somebody was sent here for it,
    # then where the id was made.
    def candidates
      guesses = [Seen[@id], (Clusters.own_name if @kind == :merchant_id), Clusters.made(@home, @id)&.name].compact
      Clusters.all(@home).sort_by.with_index { |cluster, i| [guesses.index(cluster.name) || guesses.size, i] }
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
      found, = Clusters.ask(Clusters.all(@home)) { merchant_id(it.db) }
      merchant = found.first or return
      Gate.new(@home, merchant).undo
    end

    def clock = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end
end
