# frozen_string_literal: true

require "digest"
require "securerandom"

module Jwallet
  module Shared
    # Ids are UUIDs everywhere. Checking the shape before querying turns a
    # malformed id into "not found" instead of a database type error.
    module Ids
      UUID = /\A\h{8}-\h{4}-\h{4}-\h{4}-\h{12}\z/

      module_function

      # An id for a row of a table that never stops growing. It begins with one
      # of sixteen digits and then the time, so new rows stand in sixteen places
      # of the table and not everywhere: what the database needs to add one is in
      # its memory, however many years of rows there are. A UUIDv7 begins with
      # the time alone, and in CockroachDB all writes would go to one range.
      # 78 bits are random, 66 where there are cells.
      def fresh
        time = format("%011x", Process.clock_gettime(Process::CLOCK_REALTIME, :millisecond))
        random = SecureRandom.uuid
        "#{random[0]}#{time[0, 7]}-#{time[7, 4]}-8#{here || random[15, 3]}#{random[18..]}"
      end

      # An id for what stays in the cell it was made in, a wallet or a shop's
      # settings. Random, and where there are cells it says in which one.
      def lasting
        here ? SecureRandom.uuid.tap { it[14, 4] = "8#{here}" } : SecureRandom.uuid
      end

      # The three digits that stand for a cell in the ids made there. They
      # come from its name, so nobody hands out numbers.
      def mark(cell) = Digest::SHA256.hexdigest("cell:#{cell}")[0, 3]

      # The mark in an id, or nil. Ids made by `fresh` before there were cells
      # have random digits there, so for those it is a first guess and no more.
      def mark_of(id) = (id[15, 3].downcase if uuid?(id) && id[14] == "8")

      # Runs the block for another cell: the ids it makes are of that one.
      def made_in(mark)
        before = Thread.current[:ids_mark]
        Thread.current[:ids_mark] = mark
        yield
      ensure
        Thread.current[:ids_mark] = before
      end

      # The mark of the cell this process belongs to (CELL), or nil without cells.
      def here
        return Thread.current[:ids_mark] if Thread.current[:ids_mark]
        return @here if defined?(@here)

        @here = ENV["CELL"].to_s.empty? ? nil : mark(ENV.fetch("CELL"))
      end

      def uuid?(value) = value.is_a?(String) && value.match?(UUID)
    end
  end
end
