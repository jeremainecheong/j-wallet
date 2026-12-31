# frozen_string_literal: true

module Placement
  # Looks after one shop that lives elsewhere or is about to: copies it, keeps
  # the copy up to date in the right direction, and switches when asked.
  #
  # It holds nothing that is not in one of the two databases. After a crash,
  # tick finds out where things stand and goes on from there.
  class Caretaker
    CLOSE_ENOUGH = 1.0 # seconds behind, before a switch is tried
    RETRY_AFTER = 5.0

    attr_reader :merchant_id

    # say: called with what happens, as an event name and facts.
    def initialize(home, merchant_id, cluster, say: ->(_event, **) {}, step: ->(_name) {})
      @home = Clusters.own(home)
      @away = Clusters.named(home, cluster)
      @merchant_id = merchant_id
      @say = say
      @step = step
      @gate = Gate.new(home, merchant_id, clusters: [@home, @away])
      @not_before = 0
    end

    # Does the next thing there is to do. wanted: the name of the cluster the
    # shop should live on.
    def tick(wanted)
      live = @gate.live
      return (@gate.undo if quiet_since_long?) unless live

      import if @copied.nil? && live.home? && copy(@away).through("sales").nil?
      follow(live)
      [@settings, @sales].each { it.hurry = wanted != live.name }
      return if wanted == live.name || now < @not_before || !ready?

      switch(live, live.home? ? @away : @home)
    end

    def stop = [@settings, @sales].compact.each(&:stop)

    # How the copy stands: {lives_on:, behind:, rows:}
    def status = { lives_on: @live&.name, behind: @sales&.behind&.round(2), rows: @sales&.rows }

    private

    # A switch of our own ends within tick, so a closed gate here is somebody
    # else's: give them a moment.
    def quiet_since_long?
      @closed_since ||= now
      return false if now - @closed_since < 1

      @closed_since = nil
      true
    end

    def import
      moment = clock(@home)
      started = now
      @say.call("import.started", merchant_id:)
      target = copy(@away)
      rows = nil
      target.import(moment) { rows = Import.new(@home.db, target, at: moment).call }
      @say.call("import.done", merchant_id:, rows:, seconds: (now - started).round(1))
      @copied = true
    end

    def follow(live)
      @closed_since = nil
      if @live != live
        @sales&.stop
        @sales = nil
        @live = live
      end
      @settings = follower(@home, @away, "settings") unless @settings&.alive?
      @sales = follower(live, live.home? ? @away : @home, "sales") unless @sales&.alive?
    end

    def follower(from, to, part)
      Follower.new(from, copy(to), part:).start
    end

    # The first switch is preceded by comparing every row while payments go on:
    # the copy stands still at a moment, and the source is read as it was then.
    def ready?
      behind = [@settings, @sales].map { it.behind.round(2) }
      if behind.max > CLOSE_ENOUGH
        @say.call("copy.behind", merchant_id:, to: @live.home? ? @away.name : @home.name, seconds: behind,
                                 rows: @sales.rows, writing: @sales.writing)
        @not_before = now + 1
        return false
      end
      return true if @compared == @live

      found = %w[settings sales].zip([@settings, @sales]).flat_map do |part, follower|
        from = part == "settings" ? @home : @live
        to = from.home? ? @away : @home
        follower.paused { |moment| Audit.differences(from.db, to.db, merchant_id, part:, at: moment) }.to_a
      end
      @say.call(found.empty? ? "compare.same" : "compare.different", merchant_id:, found:)
      @compared = @live if found.empty?
      @not_before = now + RETRY_AFTER if found.any?
      false # the copy stood still, so let it catch up first
    end

    def switch(from, to)
      result = Switch.new(@home.db, merchant_id, from:, to:, follower: @sales, step: @step).call
      @say.call(result.switched? ? "switch.done" : "switch.undone", merchant_id:, to: to.name, closed_ms: result.closed_ms,
                                                                    steps: result.steps, reason: result.reason)
      return @not_before = now + RETRY_AFTER unless result.switched?

      @compared = nil
      follow(to)
    end

    def copy(cluster) = Copy.new(cluster.db, cluster.home? ? @away : @home, merchant_id)
    def clock(cluster) = cluster.db.get(Clusters::NOW)
    def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end
end
