# frozen_string_literal: true

module Jwallet
  module Demo
    class Burst
      # How many payments may be under way at once, so that a burst takes only
      # what everybody else leaves over. While it runs, somebody else's wallet is
      # read again and again. As long as that is about as quick as before the
      # burst, one more payment may run; when it slows down, half of them must
      # stop. The rule that keeps the internet from choking (additive increase,
      # multiplicative decrease), with other people's waiting as the signal.
      class Pace
        SLOWER = 2.5 # times the usual
        GRACE = 15.0 # ms on top of the usual that nobody notices

        attr_reader :limit, :usual, :slowed

        # usual: ms the read takes when nothing else goes on.
        def initialize(most:, usual:, start: 2)
          @most = most
          @usual = usual
          @limit = [start, most].min
          @running = 0
          @slowed = 0
          @lock = Mutex.new
          @room = ConditionVariable.new
        end

        def bearable = [usual * SLOWER, usual + GRACE].max

        # What the latest read took, in ms.
        def heard(took)
          @lock.synchronize do
            if took > bearable
              @slowed += 1 if @limit > 1
              @limit = [@limit / 2, 1].max
            elsif @limit < @most
              @limit += 1
              @room.broadcast
            end
          end
        end

        # Runs the block when there is room for it.
        def pass
          @lock.synchronize do
            @room.wait(@lock) while @running >= @limit
            @running += 1
          end
          yield
        ensure
          @lock.synchronize do
            @running -= 1
            @room.signal
          end
        end
      end
    end
  end
end
