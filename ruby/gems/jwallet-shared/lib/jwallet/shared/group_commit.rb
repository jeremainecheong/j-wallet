# frozen_string_literal: true

require "sequel"
require_relative "db"

module Jwallet
  module Shared
    # Lets requests that arrive together share one piece of work, such as one
    # database transaction. The method is flat combining (Hendler, Incze,
    # Shavit and Tzafrir, 2010) with a few combiners instead of one:
    #
    # - A request that finds a lane free becomes its leader. It takes whoever
    #   is waiting, does everyone's work in one go and hands out the answers.
    # - The others only wait. What arrives meanwhile is the next group, and its
    #   first member leads it.
    #
    # So there is no background thread and no timer. A lone request leads a
    # group of one at once and waits for nobody; the busier it gets, the larger
    # the groups and the cheaper each request.
    #
    # The largest group is found out, not set. As with TCP's congestion window,
    # it doubles until a group takes longer than target seconds. From then on it
    # grows by a little while full groups finish in time, and shrinks by a share
    # when one does not. A slow database gets smaller groups.
    #
    # Two groups at once that need the same row would only wait for each other
    # in the database. With key: (a function from a request to what it locks),
    # a group leaves out whoever needs what another lane is working on, and
    # they go with the first group formed after that one is done. Requests with
    # the same key may well be in the same group.
    #
    # The block gets an array of what was submitted and returns an array of
    # answers in the same order. An answer that is an Exception is raised to
    # the one who asked. If the block itself raises, everyone gets that error.
    class GroupCommit
      Waiter = Struct.new(:request, :key, :inbox, :answer)
      LEAD = Object.new.freeze
      DONE = Object.new.freeze
      GROW = 8
      SHRINK = 0.7

      class Unanswered < StandardError; end

      # Sees what groups do; jwallet-telemetry's metrics listen here.
      module Silent
        module_function

        # A group is done: name:, size:, limit: (the largest the next one may be), seconds:.
        def group(**) = nil
        # The database would not take this group whole, so its halves are tried: error, name:, size:.
        def split(_error, **) = nil
      end

      @by_use = {}
      @registry = Mutex.new

      class << self
        attr_writer :observer

        def observer = @observer || Silent

        # Off, every request goes by itself, as before there were groups.
        def on? = ENV.fetch("GROUP_COMMIT", "1") != "0"

        # The one GroupCommit of this name for this database, made on first use.
        def for(name, db, **, &)
          @registry.synchronize { @by_use[[name, db.object_id]] ||= new(name:, **settings, **, &) }
        end

        # Runs the block for all items, and when that fails for each half of
        # them by itself, and so on. So one item the database will not take
        # costs the others a few more tries and nothing else. The block returns
        # {item => answer}; an item that fails alone has no answer.
        def in_halves(items, name:, &work)
          return {} if items.empty?

          yield(items)
        rescue *NOT_THEIR_FAULT
          raise
        rescue StandardError => e
          observer.split(e, name:, size: items.size)
          return {} if items.size == 1

          items.each_slice((items.size + 1) / 2).map { in_halves(it, name:, &work) }.reduce(:merge)
        end

        private

        def settings
          { lanes: Integer(ENV.fetch("GROUP_LANES", "2")), most: Integer(ENV.fetch("GROUP_MOST", "256")),
            target: Float(ENV.fetch("GROUP_SECONDS", "0.3")) }
        end
      end

      # Nothing to do with who is in the group.
      NOT_THEIR_FAULT = [Db::RetriesExhausted, Sequel::DatabaseConnectionError, Sequel::DatabaseDisconnectError,
                         Sequel::PoolTimeout].freeze

      attr_reader :limit

      def initialize(name: :work, lanes: 2, most: 256, least: 8, target: 0.3, key: nil, &work)
        @name = name
        @lanes = lanes
        @least = least
        @most = most
        @target = target
        @limit = [32, most].min
        @doubling = true
        @key = key
        @work = work
        @lock = Mutex.new
        @waiting = []
        @leading = 0
        @busy = Set.new
      end

      def submit(request)
        me = Waiter.new(request, @key&.call(request), Thread::Queue.new)
        lead(me) if first?(me) || me.inbox.pop.equal?(LEAD)
        raise me.answer if me.answer.is_a?(Exception)

        me.answer
      end

      def waiting = @lock.synchronize { @waiting.size }

      private

      def first?(asker)
        @lock.synchronize do
          next start(asker) if @leading < @lanes && free?(asker)

          @waiting << asker
          false
        end
      end

      def lead(leader)
        group = @lock.synchronize { gather(leader) }
        answer(group)
      ensure
        hand_over(group || [leader])
      end

      # Within the lock, all of these.

      def free?(waiter) = waiter.key.nil? || !@busy.include?(waiter.key)

      def start(leader)
        @busy << leader.key if leader.key
        @leading += 1
      end

      # The leader's own key is busy by now, with the leader.
      def gather(leader)
        room = @limit - 1
        joining, @waiting = @waiting.partition { |one| (free?(one) || one.key == leader.key) && (room -= 1) >= 0 }
        group = [leader, *joining]
        group.each { @busy << it.key if it.key }
      end

      # Whatever happens, nobody is left waiting.
      def answer(group)
        started = now
        answers = @work.call(group.map(&:request))
        raise Unanswered, "#{answers.size} answers for #{group.size} requests" unless answers.size == group.size

        group.zip(answers) { |waiter, answer| waiter.answer = answer }
      rescue Exception => e # rubocop:disable Lint/RescueException -- the others must hear of a killed leader too
        group.each { it.answer = e }
        raise unless e.is_a?(StandardError)
      ensure
        group.drop(1).each { it.inbox << DONE }
        adjust(group.size, now - started)
      end

      # The next group forms around whoever has waited longest. Lanes that had
      # nobody they could take may have somebody now.
      def hand_over(group)
        @lock.synchronize do
          @leading -= 1
          group.each { @busy.delete(it.key) }
          while @leading < @lanes && (following = @waiting.find { free?(it) })
            @waiting.delete_if { it.equal?(following) }
            start(following)
            following.inbox << LEAD
          end
        end
      end

      def adjust(size, seconds)
        @lock.synchronize do
          if seconds > @target
            @doubling = false
            @limit = [(@limit * SHRINK).floor, @least].max if size > @least
          elsif size >= @limit
            @limit = [@doubling ? @limit * 2 : @limit + GROW, @most].min
          end
        end
        GroupCommit.observer.group(name: @name, size:, limit: @limit, seconds:)
      end

      def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end
  end
end
