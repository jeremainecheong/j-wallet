# frozen_string_literal: true

module Features
  # Turns a switch off when requests that use its feature keep failing in ways
  # nobody foresaw: a bug, not a refusal and not a database that is away.
  #
  # In the last minute, in this process, at least FAILURES of them and a fifth
  # of all that used the feature must have failed, and requests that use no
  # feature must do clearly better: when everything fails, it is not the
  # feature's doing. If it goes wrong at one or two shops only those lose it. From
  # SPREAD shops on, everybody does.
  #
  # It never turns anything on again. A person does, once they know why.
  module Watch
    WINDOW = 60
    SLICE = 10
    FAILURES = 5
    SHARE = 0.2
    SPREAD = 3
    # Stands for all requests that used no feature.
    OTHERS = :others
    NOTES = :features_used
    private_constant :NOTES

    @lock = Mutex.new
    # {feature => {slice of time => {shop => [requests, failures]}}}
    @counts = {}

    class << self
      attr_writer :clock

      # Runs one request. failure tells an unexpected error from an answer.
      def request(failure:)
        before = Thread.current[NOTES]
        notes = Thread.current[NOTES] = {}
        failed = false
        yield
      rescue StandardError => e
        failed = failure.call(e)
        raise
      ensure
        Thread.current[NOTES] = before
        settle(notes, failed) if notes
      end

      # This request uses the feature at the shop, or at one it cannot name.
      def note(key, merchant_id) = Thread.current[NOTES]&.store(key, merchant_id)

      # It used the feature, and that went well.
      def done(key)
        notes = Thread.current[NOTES] or return
        shop = notes.delete(key)
        count(key, shop, false)
      end

      # Somebody turned these on, so what happened before says nothing any more.
      def forget(keys = nil) = @lock.synchronize { keys ? keys.each { @counts.delete(it) } : @counts.clear }

      private

      def settle(notes, failed)
        return count(OTHERS, nil, failed) if notes.empty?

        notes.each do |key, shop|
          count(key, shop, failed)
          act(key, shop) if failed
        end
      end

      def count(key, shop, failed)
        Features.observer.used(key, failed:) unless key == OTHERS
        slice = now / SLICE
        @lock.synchronize do
          slices = (@counts[key] ||= {})
          unless slices.key?(slice)
            slices.delete_if { |old, _| old <= slice - (WINDOW / SLICE) }
            slices[slice] = {}
          end
          tally = (slices[slice][shop] ||= [0, 0])
          tally[0] += 1
          tally[1] += 1 if failed
        end
      end

      # {shop => [requests, failures]} of the last minute
      def recent(key)
        oldest = (now / SLICE) - (WINDOW / SLICE)
        @lock.synchronize do
          slices = @counts.fetch(key, {}).select { |slice, _| slice > oldest }.values
          slices.reduce({}) { |all, shops| all.merge(shops) { |_, one, other| one.zip(other).map(&:sum) } }
        end
      end

      def act(key, shop)
        shops = recent(key)
        everywhere = shop.nil? || shops.count { |_, (_, failures)| failures.positive? } >= SPREAD
        all = shops.values.transpose.map(&:sum)
        if everywhere && bad?(all)
          Desk.stop_by_itself(Live.db, key, nil, failures: all.last)
          forget([key])
        elsif shop && bad?(shops[shop])
          Desk.stop_by_itself(Live.db, key, shop, failures: shops[shop].last)
        end
      rescue StandardError => e
        # The request has its own error to report.
        Features.observer.failed(e)
      end

      def bad?((requests, failures))
        return false if failures < FAILURES || failures < requests * SHARE

        others, others_failed = recent(OTHERS).fetch(nil, [0, 0])
        others.zero? || failures.fdiv(requests) > 2 * others_failed.fdiv(others)
      end

      def now = @clock ? @clock.call : Process.clock_gettime(Process::CLOCK_MONOTONIC, :second)
    end
  end
end
