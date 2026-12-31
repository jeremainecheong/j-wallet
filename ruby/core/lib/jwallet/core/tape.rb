# frozen_string_literal: true

require "securerandom"
require "jwallet_proto"

module Jwallet
  module Core
    # The last calls core answered, kept while somebody reads them, so that a
    # new version can be asked the same (bin/shadow).
    #
    # It must never cost a customer anything. It lives in memory, holds a
    # bounded number of bytes, and when the reader is too slow it leaves calls
    # out and says how many, rather than wait. Nobody reading for LEASE seconds
    # ends the recording and forgets what was not read.
    class Tape
      Entry = Jwallet::Core::V1::TapeEntry

      LEASE = 10
      MOST_BYTES = 64 * 1024 * 1024
      # gRPC refuses messages above 4 MB.
      PAGE_BYTES = 2 * 1024 * 1024

      Page = Data.define(:tape_id, :next, :entries, :lost, :until, :more)

      def initialize(most_bytes: MOST_BYTES, lease: LEASE, clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) })
        @most_bytes = most_bytes
        @lease = lease
        @clock = clock
        @lock = Mutex.new
        @listened_until = -Float::INFINITY
        clear
      end

      # Asked on every call, so it takes no lock. A moment too early or late does no harm.
      def recording? = @clock.call < @listened_until

      def add(entry)
        size = entry.request.bytesize + entry.response.bytesize + 200
        @lock.synchronize do
          next stop unless recording?
          next @lost += 1 if @bytes + size > @most_bytes

          @entries << [entry, size]
          @bytes += size
        end
      end

      # What came after a place on the tape. Reading on from there also says that everything before it has arrived.
      def read(tape_id:, after:)
        @lock.synchronize do
          start unless recording? && tape_id == @id
          @listened_until = @clock.call + @lease
          forget(after) if tape_id == @id
          page(nanos)
        end
      end

      private

      # Within the lock, all of these.

      def clear
        @id = SecureRandom.hex(8)
        @entries = []
        @bytes = 0
        @first = 0
        @lost = 0
      end
      alias start clear

      def stop
        clear unless @entries.empty?
      end

      def forget(after)
        read = (after - @first).clamp(0, @entries.size)
        @bytes -= @entries.shift(read).sum(&:last)
        @first += read
      end

      def page(now)
        room = PAGE_BYTES
        entries = @entries.take_while { |_, size| (room -= size) >= 0 }
        entries = @entries.first(1) if entries.empty?
        Page.new(tape_id: @id, next: @first + entries.size, entries: entries.map(&:first), lost: @lost, until: now,
                 more: entries.size < @entries.size)
      end

      def nanos = Process.clock_gettime(Process::CLOCK_REALTIME, :nanosecond)
    end
  end
end
