# frozen_string_literal: true

require "json"

module LedgerLog
  # The ids of new journals, as they are committed, straight from the
  # database's log of commits (a changefeed on this connection, without Kafka).
  #
  # Now and then the stream says "resolved": every journal committed up to that
  # moment has been sent. That is the cursor to start from next time, so none
  # is missed across a restart.
  class Feed
    START = "00000000-0000-0000-0000-000000000000"
    # The database forgets how it got to an old state after some hours.
    TOO_OLD = /GC threshold|exist at the specified cursor time/
    SQL = "CREATE CHANGEFEED FOR TABLE %<table>s WITH envelope = 'key_only', initial_scan = 'no', " \
          "resolved = '1s', min_checkpoint_frequency = '1s', cursor = '%<cursor>s'"

    class TooOld < StandardError; end

    # db: a connection of its own. A stream has no end, so it is closed afterwards.
    def initialize(db, table: "ledger.journals")
      @db = db
      @table = table
    end

    # Yields [:journal, id] and [:resolved, cursor] until the block breaks or
    # the connection does. When the login of this process is replaced, it goes on
    # from the last cursor with the new one.
    def follow(cursor, &)
      loop do
        cursor = @db.synchronize { |conn| follow_as_one_user(conn, cursor, &) } or break
        @db.disconnect
      end
    rescue PG::Error, Sequel::DatabaseError => e
      raise TooOld, e.message if e.message.match?(TOO_OLD)

      raise
    ensure
      @db.disconnect
    end

    private

    # Returns the cursor to go on from as somebody else, or nil when the stream ended.
    def follow_as_one_user(conn, cursor)
      read(conn, format(SQL, table: @table, cursor:)) do |message|
        yield message
        kind, value = message
        return value if kind == :resolved && !Jwallet::Shared::DbLogin.current?(@db, conn)
      end
      nil
    end

    def read(conn, sql)
      conn.send_query(sql)
      conn.set_single_row_mode
      while (result = conn.get_result)
        result.check
        result.each_row { |_table, key, value| yield message(key, value) }
      end
    end

    def message(key, value)
      return [:journal, JSON.parse(text(key)).first] if key

      [:resolved, JSON.parse(text(value)).fetch("__crdb__").fetch("resolved")]
    end

    # Bytes arrive as text, or already as bytes where the connection decodes them.
    def text(value) = value.start_with?("\\x") ? PG::Connection.unescape_bytea(value) : value
  end
end
