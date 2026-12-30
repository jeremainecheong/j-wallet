# frozen_string_literal: true

require "pg"
require "sequel"
require_relative "remembered"

module Jwallet
  module Shared
    # Many rows in one statement. A column's values travel as one array and
    # unnest() turns the arrays back into rows, so the statement stays the same
    # length however many rows there are, and building it costs Ruby little.
    module Bulk
      ENCODER = PG::TextEncoder::Array.new.freeze
      # Numbers and yes or no, which most values are, are read by pg itself. Sequel would do each in Ruby.
      READ_BY_PG = PG::TypeMapByOid.new.tap do |map|
        { 16 => PG::TextDecoder::Boolean, 20 => PG::TextDecoder::Integer, 21 => PG::TextDecoder::Integer,
          23 => PG::TextDecoder::Integer, 701 => PG::TextDecoder::Float }.each { |oid, reader| map.add_coder(reader.new(oid:)) }
      end.freeze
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
        rows = asked.empty? ? {} : asked.keys.zip(Remembered.run(db, asked.values.map(&:sql)).map { rows_of(db, it) }).to_h
        readings.to_h { |name, reading| [name, reading.take.call(rows.fetch(name, []))] }
      end

      def rows_of(db, result)
        names = result.fields.map(&:to_sym)
        others = names.each_index.filter_map do |i|
          type = result.ftype(i)
          [i, db.conversion_procs[type]] if db.conversion_procs[type] && READ_BY_PG.coders.none? { it.oid == type }
        end
        result.type_map = READ_BY_PG
        result.values.map do |values|
          others.each { |i, convert| values[i] &&= convert.call(values[i]) }
          names.zip(values).to_h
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
        Remembered.run(db, ["WITH #{parts.join(",\n")}\nSELECT 1"]).each(&:clear)
      end
      private_class_method :rows_of
    end
  end
end
