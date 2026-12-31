# frozen_string_literal: true

module Placement
  # Keeps one cell from working too hard, by sending shops to cells that have
  # room, and brings them home when it is quiet. Every cell's mover has one, and
  # looks only at its own shops: there is no central place that could take all
  # cells down with it, and a cell that cannot be reached is simply no place to go.
  #
  # Two cells may pick the same quiet one at the same moment. So the room is
  # asked for in the cell that has it, in one transaction there.
  class Keeper
    LOAD = Sequel[:placement][:load]
    ARRIVALS = Sequel[:placement][:arrivals]
    SHOPS = Plan::SHOPS
    EVERY = 5         # seconds between looks
    WINDOW = 20       # seconds of orders that say how busy a shop is
    OLD = 45          # seconds until a cell's figure is no longer believed
    HOLD = 60         # seconds that room is kept for a shop
    # Seconds whose average says how busy the cell is, so that a short rush moves nobody and a
    # quiet moment in a long one does not start the wait again.
    PATIENCE = Float(ENV.fetch("CELL_PATIENCE_SECONDS", "20"))
    # Seconds a shop stays where it was sent, at least.
    STAY = Float(ENV.fetch("CELL_STAY_SECONDS", "600"))
    # What a database does with no customers at all is nobody's share.
    IDLE = Float(ENV.fetch("CELL_IDLE", "0.05"))
    CANDIDATES = 20
    MOST_ROWS = 200_000

    def initialize(home, busy:, say: ->(_event, **) {}, clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) })
      @home = home
      @busy = busy
      @say = say
      @clock = clock
      @looked_at = -EVERY
      @figures = []
      @stuck = {}
    end

    # Call as often as you like.
    def tick
      return if @clock.call - @looked_at < EVERY

      @looked_at = @clock.call
      busy = average(@busy.call || return)
      note(busy)
      shops = Plan.wanted(@home)
      # The next are chosen when it shows what the last ones did.
      return if under_way?(shops)

      forget(shops)
      relieve(busy) || bring_home(busy, shops)
    end

    private

    def note(busy)
      row = { busy:, at: Sequel::CURRENT_TIMESTAMP }
      @home[LOAD].insert_conflict(target: :cluster, update: row).insert(cluster: Clusters.own_name, **row)
    end

    def average(busy)
      @figures.shift while @figures.any? && @figures.first[0] < @clock.call - PATIENCE
      @figures << [@clock.call, busy]
      @figures.sum(&:last) / @figures.size
    end

    # Whether the average is one of enough seconds.
    def sure? = @clock.call - @figures.first[0] > PATIENCE - EVERY - 1

    def under_way?(shops)
      settling = shops.any? { it[:automatic] && it[:decided_at] > Time.now - WINDOW }
      settling || Plan.all(@home).any? { it[:lives_on] != it[:wanted] }
    end

    def relieve(busy)
      return unless busy > Balance::HOT && sure?

      own = Balance::Cell.new(name: Clusters.own_name, busy:)
      moves = Balance.plan(own, cells_with_figures, shops_here(busy)) { free?(it.shop.id) && room?(it) }
      return @say.call("balance.stuck", busy: busy.round(2)) if moves.empty?

      moves.each do |move|
        Plan.new(@home, move.shop.id).move(move.to, why: "#{own.name} was #{(busy * 100).round}% busy")
        @say.call("balance.sent", merchant_id: move.shop.id, to: move.to, busy: busy.round(2), share: move.shop.busy.round(3))
      end
      # What was measured before says nothing about the cell without them.
      @figures.clear
    end

    def bring_home(busy, shops)
      own = Balance::Cell.new(name: Clusters.own_name, busy:)
      shops.select { it[:automatic] && it[:wanted] != own.name && it[:decided_at] < Time.now - STAY }.each do |row|
        away = Clusters.named(@home, row[:cluster])
        there = figure(away)&.busy or next
        id = row[:merchant_id]
        shop = shares(away.db, there).find { it.id == id } || Balance::Shop.new(id:, busy: 0.0, rows: 0)
        next unless Balance.home?(own, shop)

        Plan.new(@home, shop.id).move(own.name, why: "#{own.name} has room again")
        @say.call("balance.brought_home", merchant_id: shop.id, from: away.name, busy: busy.round(2))
        break
      rescue Reach::Unreachable
        next
      end
    end

    # A shop that has been home for a while needs no copy any more.
    def forget(shops)
      done = shops.select { it[:automatic] && it[:wanted] == Clusters.own_name && it[:decided_at] < Time.now - STAY }
      Clusters.ask(done) { Plan.new(@home, it[:merchant_id]).forget }
    end

    # The other cells that answer and have said lately how busy they are.
    def cells_with_figures = Clusters.ask(Clusters.others) { figure(it) }.first

    # Room that is promised counts as taken.
    def figure(cluster)
      row = cluster.db[LOAD].where(cluster: cluster.name).where { at > Sequel.lit("now() - ?::INTERVAL", "#{OLD} seconds") }.first
      row && Balance::Cell.new(name: cluster.name, busy: row[:busy] + promised(cluster.db))
    end

    def promised(db, except: nil)
      rows = db[ARRIVALS].where { expires_at > Sequel::CURRENT_TIMESTAMP }
      rows = rows.exclude(merchant_id: except) if except
      rows.sum(:busy).to_f
    end

    # The busiest shops that live here and nobody is moving.
    def shops_here(busy)
      known = @home[SHOPS].select_map(:merchant_id).to_set
      shares(@home, busy).reject { known.include?(it.id) }.first(CANDIDATES).map { it.with(rows: rows_of(it.id)) }
    end

    # Each shop's part of a cell's work, the largest first: its part of the orders made in the last
    # WINDOW. Ids of orders begin with one of sixteen digits and then the time, so this reads those
    # orders and nothing else.
    def shares(db, busy)
      now = db.get(Sequel.lit("(extract(epoch FROM now()) * 1000)::INT8"))
      from, to = [now - (WINDOW * 1_000), now + 5_000].map { format("%011x", it) }
      ranges = (0..15).map do |digit|
        first, last = [from, to].map { "#{digit.to_s(16)}#{it[0, 7]}-#{it[7, 4]}-0000-0000-000000000000" }
        "SELECT merchant_id FROM orders.orders WHERE id >= '#{first}' AND id < '#{last}'"
      end
      orders = ranges.join(" UNION ALL ")
      counts = db["SELECT merchant_id, count(*) AS n FROM (#{orders}) GROUP BY merchant_id ORDER BY n DESC"].all
      total = counts.sum { it[:n] }
      counts.map { Balance::Shop.new(id: it[:merchant_id], busy: [busy - IDLE, 0].max * it[:n] / total, rows: 0) }
    end

    # About how many rows a move copies: eight for each sale, and it stops counting where it no longer matters.
    def rows_of(merchant_id)
      8 * @home.from(@home[Orders::TABLE].where(merchant_id:).select(1).limit(MOST_ROWS / 8)).count
    end

    # Whether nothing keeps the shop here. Asked again after STAY.
    def free?(id)
      return false if @stuck[id]&.>(@clock.call)
      return true if Plan.new(@home, id).blockers.empty?

      @stuck[id] = @clock.call + STAY
      false
    end

    # Asks for the room, there.
    def room?(move)
      cluster = Clusters.named(@home, move.to)
      Jwallet::Shared::Db.transaction(cluster.db) do |db|
        busy = db[LOAD].where(cluster: cluster.name).for_update.get(:busy)
        next false if busy + promised(db, except: move.shop.id) + move.shop.busy > Balance::ROOM

        promise = { busy: move.shop.busy, expires_at: Sequel.lit("now() + ?::INTERVAL", "#{HOLD} seconds") }
        db[ARRIVALS].insert_conflict(target: :merchant_id, update: promise).insert(merchant_id: move.shop.id, **promise)
        true
      end
    rescue Reach::Unreachable, Jwallet::Shared::Db::RetriesExhausted
      false
    end
  end
end
