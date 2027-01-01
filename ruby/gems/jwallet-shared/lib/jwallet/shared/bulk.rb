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
      READ_TYPES = READ_BY_PG.coders.to_set(&:oid).freeze
      # What an array cannot hold, and how it travels instead.
      SENT_AS = { "JSONB" => "STRING", "BYTES" => "STRING" }.freeze
      LOCKS = { update: "FOR UPDATE", share: "FOR SHARE" }.freeze

      # A query and what to make of its rows, which are hashes as a dataset's are. sql may be nil: no rows.
      # With plain: they are arrays, in the order of the SELECT. That costs a third, for when there are thousands.
      Reading = Data.define(:sql, :take, :plain) do
        def self.of(sql, plain: false, &take) = new(sql:, take: take || :itself.to_proc, plain:)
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
        results = asked.empty? ? [] : Remembered.run(db, asked.values.map(&:sql))
        rows = asked.zip(results).to_h { |(name, reading), result| [name, rows_of(db, result, plain: reading.plain)] }
        readings.to_h { |name, reading| [name, reading.take.call(rows.fetch(name, []))] }
      end

      # pg makes the hashes itself. Making them here, with zip and to_h, was a tenth of what a payment cost core.
      def rows_of(db, result, plain: false)
        result.type_map = READ_BY_PG
        result.field_name_type = :symbol
        rows = plain ? result.values : result.to_a
        result.fields.each_with_index do |name, i|
          type = result.ftype(i)
          convert = db.conversion_procs[type] unless READ_TYPES.include?(type)
          next unless convert

          at = plain ? i : name
          rows.each { |row| (value = row[at]) && row[at] = convert.call(value) }
        end
        rows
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
