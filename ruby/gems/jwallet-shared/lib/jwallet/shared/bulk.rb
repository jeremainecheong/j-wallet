# frozen_string_literal: true

require "pg"
require "sequel"

module Jwallet
  module Shared
    # Many rows in one statement. A column's values travel as one array and
    # unnest() turns the arrays back into rows, so the statement stays the same
    # length however many rows there are, and building it costs Ruby little.
    module Bulk
      ENCODER = PG::TextEncoder::Array.new.freeze
      # What an array cannot hold, and how it travels instead.
      SENT_AS = { "JSONB" => "STRING", "BYTES" => "STRING" }.freeze
      LOCKS = { update: "FOR UPDATE", share: "FOR SHARE" }.freeze

      # A query and what to make of its rows, which are hashes as a dataset's are. sql may be nil: no rows.
      Reading = Data.define(:sql, :take) do
        def self.of(sql, &take) = new(sql:, take: take || :itself.to_proc)
      end

      module_function

      # INSERT for rows, each an array of values in the order of columns,
      # which is {name => SQL type}. Returns nil when there are no rows.
      def insert_sql(db, table, columns, rows)
        return if rows.empty?

        names = columns.keys.map { db.literal(it) }
        values = columns.each_with_index.map do |(name, type), i|
          "v.c#{i}#{"::#{type}" if SENT_AS.key?(type)} AS #{db.literal(name)}"
        end
        "INSERT INTO #{db.literal(table)} (#{names.join(', ')}) SELECT #{values.join(', ')} FROM #{rows_sql(db, columns.values,
                                                                                                            rows)}"
      end

      # "unnest(...) AS v(c0, c1, ...)" for rows of the given SQL types.
      def rows_sql(db, types, rows)
        arrays = types.each_index.map { |i| array(db, rows.map { it[i] }, types[i]) }
        "unnest(#{arrays.join(', ')}) AS v(#{types.each_index.map { "c#{it}" }.join(', ')})"
      end

      def array(db, values, type) = "#{db.literal(ENCODER.encode(values))}::#{SENT_AS.fetch(type, type)}[]"

      # The rows with these ids, by id; locked too when mode is one of LOCKS. The lookup join
      # reads exactly these rows: an IN list may read a whole small table, and
      # then waits for everybody else's rows. Ids go in order, as everywhere.
      def find(db, table, ids, **) = read(db, found: finding(db, table, ids, **)).fetch(:found)

      # find as a Reading, to be read together with others.
      def finding(db, table, ids, mode: nil, key: :id)
        return Reading.of(nil) { {} } if ids.empty?

        name = db.literal(key)
        rows = rows_sql(db, ["UUID"], ids.uniq.sort.zip)
        lock = "#{LOCKS.fetch(mode)} OF t" if mode
        Reading.of("SELECT t.* FROM #{rows} INNER LOOKUP JOIN #{db.literal(table)} AS t ON t.#{name} = v.c0 #{lock}") do |found|
          found.to_h { [it.fetch(key), it] }
        end
      end

      # Runs several queries in one round trip, in order, and returns what
      # their Readings make of them, by the same names. Later queries see what
      # earlier ones locked. Inside a transaction, one that fails fails all.
      def read(db, **readings)
        asked = readings.select { |_, reading| reading.sql }
        rows = asked.empty? ? {} : asked.keys.zip(fetch_all(db, asked.values.map(&:sql))).to_h
        readings.to_h { |name, reading| [name, reading.take.call(rows.fetch(name, []))] }
      end

      def fetch_all(db, statements)
        results = db.synchronize do |conn|
          # As for any query of Sequel's: its own error classes, and a dead connection leaves the pool.
          db.send(:check_database_errors) do
            conn.check_disconnect_errors do
              db.log_connection_yield(statements.first, conn) do
                conn.send_query(statements.join(";\n"))
                collect(conn)
              end
            end
          end
        end
        results.map { rows_of(db, it) }
      end

      # Every result has to be taken, also after one that failed.
      def collect(conn)
        results = []
        while (result = conn.get_result)
          results << result
        end
        results.each(&:check)
      end

      def rows_of(db, result)
        names = result.fields.map(&:to_sym)
        procs = names.each_index.map { db.conversion_procs[result.ftype(it)] }
        result.values.map do |values|
          row = {}
          names.each_with_index do |name, i|
            value = values[i]
            convert = procs[i]
            row[name] = value && convert ? convert.call(value) : value
          end
          row
        end
      ensure
        result.clear
      end

      # Runs several writes as one statement and so in one round trip. Each
      # runs once and completely, whether or not anything reads its result.
      def run_together(db, statements)
        statements = statements.compact
        return if statements.empty?

        parts = statements.each_with_index.map { |sql, i| "s#{i} AS (#{sql} RETURNING 1)" }
        db.run("WITH #{parts.join(",\n")}\nSELECT 1")
      end
      private_class_method :fetch_all, :collect, :rows_of
    end
  end
end
