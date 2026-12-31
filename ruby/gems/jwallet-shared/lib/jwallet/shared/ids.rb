# frozen_string_literal: true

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
      # 78 bits are random.
      def fresh
        time = format("%011x", Process.clock_gettime(Process::CLOCK_REALTIME, :millisecond))
        random = SecureRandom.uuid
        "#{random[0]}#{time[0, 7]}-#{time[7, 4]}-8#{random[15..]}"
      end

      def uuid?(value) = value.is_a?(String) && value.match?(UUID)
    end
  end
end
