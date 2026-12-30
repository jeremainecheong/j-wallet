# frozen_string_literal: true

module Jwallet
  module Demo
    # Lets real ledger code write history.
    #
    # Core stamps rows with the database's now(), and it must: that is what
    # production does. So the builder runs core's code unchanged and notes, for
    # every transaction, which moment of the story it stands for. All rows a
    # transaction writes carry its now(), so afterwards Backdate can move each
    # one to its place in the story exactly. That takes a now() of its own for
    # each: where two transactions begin in the same microsecond, which happens
    # on a fast machine, the later one begins again.
    #
    # Outside Timeline.at nothing changes: live activity happens now.
    module Timeline
      KEY = :jwallet_demo_moment
      UNDER_WAY = :jwallet_demo_events
      STEP = 1.0..3.0 # seconds between the transactions of one action

      # Another transaction has this now() already.
      class SameInstant < StandardError; end

      # Wraps Shared::Db.transaction, the outermost transaction of every core operation.
      module Hook
        def transaction(db, **)
          Timeline.once_done do |events|
            super(db, **) do |inner|
              events.clear # of an attempt that is being made again
              Timeline.note(inner)
              yield inner
            end
          end
        rescue SameInstant
          retry # nothing has been written yet
        end
      end

      # Events carry the moment they stand for, so that whoever reads them
      # knows old news when they see it: the mailer mails nobody about June.
      module EventHook
        private

        def row(**)
          moment = Timeline.moment or return super
          super.merge(event_id: SecureRandom.uuid, created_at: moment).tap { Timeline.note_event(it, **) }
        end
      end

      @notes = Queue.new
      @events = Queue.new
      @taken = Set.new
      @lock = Mutex.new

      module_function

      def install!
        Jwallet::Shared::Db.singleton_class.prepend(Hook)
        Jwallet::Shared::Outbox.singleton_class.prepend(EventHook)
      end

      # Runs the block as if it were `moment` (a Time).
      def at(moment)
        previous = Thread.current[KEY]
        Thread.current[KEY] = moment
        yield
      ensure
        Thread.current[KEY] = previous
      end

      # The current moment of the story, or nil when live.
      def moment = Thread.current[KEY]

      def pass(seconds)
        Thread.current[KEY] += seconds if moment
      end

      def note(db)
        return unless moment

        wall = db.get(Sequel.lit("now()::STRING"))
        @lock.synchronize { @taken.add?(wall) } or raise SameInstant
        pass(rand(STEP))
        @notes << [wall, moment]
      end

      # Yields a list for the events of a transaction, and keeps them only if it goes through.
      def once_done
        Thread.current[UNDER_WAY] = events = []
        yield(events).tap { events.each { @events << it } }
      ensure
        Thread.current[UNDER_WAY] = nil
      end

      def note_event(row, payload:, event_type:, **)
        event = { "event_id" => row[:event_id], "event_type" => event_type, "created_at" => row[:created_at],
                  "payload" => JSON.parse(JSON.generate(payload)) }
        (Thread.current[UNDER_WAY] || @events) << event
      end

      # Hands over everything noted since the last call: [now(), moment] pairs, and events.
      def drain
        @lock.synchronize { @taken.clear }
        Array.new(@notes.size) { @notes.pop }
      end

      def drain_events = Array.new(@events.size) { @events.pop }
    end
  end
end
