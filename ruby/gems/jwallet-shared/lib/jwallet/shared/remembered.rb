# frozen_string_literal: true

require "pg"
require "sequel"

module Jwallet
  module Shared
    # Sends SQL to the database as statements it has seen before, so that it
    # plans each of them once for a connection and not every time. Planning was
    # a sixth of what paying cost the database.
    #
    # The arrays in the SQL ('{...}'::UUID[], what Bulk writes) are taken out
    # and sent beside it as parameters. What is left is the same text however
    # many rows there are. All statements travel together, in libpq's pipeline
    # mode, so it is still one round trip.
    #
    # Everything else in the SQL has to be constant: a time or an id in it
    # makes it a new statement every time. Past MOST texts nothing more is
    # remembered, so such a mistake costs speed and not the database's memory.
    module Remembered
      MOST = 500
      # Every string in the SQL, one after another, so that nothing inside one
      # can be taken for an array.
      STRING = /'([^']*+(?:''[^']*+)*+)'(?:::([A-Z0-9]+)\[\])?/
      # A table got a new column, say. The database will not run what it planned before that.
      OUTDATED = /cached plan must not change result type/

      @names = {}
      # {connection => {name => what the statement is called there}}
      @known = ObjectSpace::WeakKeyMap.new
      @version = 0
      @lock = Mutex.new

      class << self
        # Runs the statements in order and returns their PG::Results. When one
        # fails, those after it do not run, and its error is raised.
        def run(db, statements)
          pieces = statements.map { take_apart(it) }
          tries = 0
          begin
            db.synchronize { |conn| guarded(db, conn, statements.first) { send_all(conn, pieces) } }
          rescue Sequel::DatabaseError => e
            raise unless OUTDATED.match?(e.message)
            # Its transaction is lost. Db.transaction runs it again, with new plans.
            raise Sequel::SerializationFailure, e.message if db.in_transaction?

            (tries += 1) == 1 ? retry : raise
          end
        end

        # [name or nil, text, arrays]
        def take_apart(sql)
          arrays = []
          text = sql.gsub(STRING) do |whole|
            type = Regexp.last_match(2) or next whole

            arrays << Regexp.last_match(1).gsub("''", "'")
            "$#{arrays.size}::#{type}[]"
          end
          [name(text), text, arrays]
        end

        private

        def name(text)
          @names[text] || @lock.synchronize { @names[text] ||= ("bulk_#{@names.size}" if @names.size < MOST) }
        end

        # As for any query of Sequel's: its own error classes, and a dead connection leaves the pool.
        def guarded(db, conn, sql, &)
          db.send(:check_database_errors) do
            conn.check_disconnect_errors { db.log_connection_yield(sql, conn, &) }
          end
        end

        def send_all(conn, pieces)
          known = (@known[conn] ||= {})
          conn.enter_pipeline_mode
          sent = pieces.flat_map { |name, text, arrays| send_one(conn, known, name, text, arrays) }
          conn.pipeline_sync
          results = take_all(conn, sent.size)
          conn.exit_pipeline_mode
          learn(known, sent.zip(results))
          results.each(&:check)
          sent.zip(results).filter_map { |prepared, result| result unless prepared }
        end

        # Returns, for each message sent, the name it gives to a statement or nil when it runs one.
        def send_one(conn, known, name, text, arrays)
          unless name
            conn.send_query_params(text, arrays)
            return [nil]
          end
          if known[name]
            conn.send_query_prepared(known[name], arrays)
            return [nil]
          end

          # A new name each time, since the old one stays taken when a plan was outdated.
          known[name] = "#{name}_#{@version += 1}"
          conn.send_prepare(known[name], text)
          conn.send_query_prepared(known[name], arrays)
          [name, nil]
        end

        # Forgets what the database did not take, or will not run any more.
        def learn(known, answers)
          known.clear if answers.any? { |_, result| OUTDATED.match?(result.error_message) }
          answers.each { |name, result| known.delete(name) if name && result.error_message != "" }
        end

        # Each statement's result is followed by a nil. Last comes the one of the sync.
        def take_all(conn, count)
          results = Array.new(count) do
            result = conn.get_result
            conn.get_result
            result
          end
          conn.get_result
          results
        end
      end
    end
  end
end
