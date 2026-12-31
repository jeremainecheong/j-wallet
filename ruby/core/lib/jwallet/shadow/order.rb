# frozen_string_literal: true

module Jwallet
  module Shadow
    # Runs calls side by side where that cannot matter and one after another
    # where it could. Two calls that name the same order, wallet or shop keep
    # the order they had for real, on both copies alike, unless both only read.
    # A call that names nothing may touch anything, so it runs alone.
    class Order
      Task = Struct.new(:work, :must, :waits_for, :followers, :done)
      Key = Struct.new(:writer, :readers)

      # A mistake of ours. Then there is no verdict.
      attr_reader :broken
      # How many calls there was no time for.
      attr_reader :left_out

      def initialize(workers: 8)
        @lock = Monitor.new
        @changed = @lock.new_cond
        @keys = {}
        @left_out = 0
        @unfinished = Set.new.compare_by_identity
        @ready = Queue.new
        @workers = Array.new(workers) { Thread.new { work } }
      end

      def add(keys:, reads:, must: false, &work)
        @lock.synchronize do
          task = Task.new(work:, must:, waits_for: 0, followers: [], done: false)
          before = keys.empty? ? @unfinished.to_a : keys.flat_map { take(it, task, reads) }.push(@alone)
          before.compact.uniq(&:object_id).each { follow(task, it) }
          @alone = task if keys.empty?
          @unfinished << task
          @ready << task if task.waits_for.zero?
          tidy if @keys.size > 200_000
        end
      end

      # Runs when everything before it is done, and nothing after it starts meanwhile. Also when time is up: a call
      # that is asked again gave two different answers, and leaving it out would hide that.
      def alone(&) = add(keys: [], reads: false, must: true, &)

      # Calls that have not begun by now are left out, on both copies alike.
      def finish
        @finishing = true
        @lock.synchronize { @changed.wait_until { @unfinished.empty? } }
        @ready.close
        @workers.each(&:join)
      end

      def waiting = @lock.synchronize { @unfinished.size }

      private

      # Within the lock, up to work. Returns whom the task has to wait for.
      def take(name, task, reads)
        key = @keys[name] ||= Key.new(nil, [])
        if reads
          key.readers << task
          return [key.writer]
        end
        [key.writer, *key.readers].tap do
          key.writer = task
          key.readers = []
        end
      end

      def follow(task, other)
        return if other.done || other.equal?(task)

        other.followers << task
        task.waits_for += 1
      end

      def tidy
        @keys.delete_if { |_, key| (key.writer.nil? || key.writer.done) && key.readers.all?(&:done) }
      end

      def work
        while (task = @ready.pop)
          begin
            @finishing && !task.must ? leave_out : task.work.call
          rescue StandardError => e
            warn "shadow: #{e.class}: #{e.message}\n#{e.backtrace.first(6).join("\n")}"
            @broken = e
          ensure
            finished(task)
          end
        end
      end

      def leave_out = @lock.synchronize { @left_out += 1 }

      def finished(task)
        @lock.synchronize do
          task.done = true
          task.followers.each { |other| @ready << other if (other.waits_for -= 1).zero? }
          task.followers = []
          @unfinished.delete(task)
          @changed.broadcast
        end
      end
    end
  end
end
