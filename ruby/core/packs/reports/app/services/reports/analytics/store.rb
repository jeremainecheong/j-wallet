# frozen_string_literal: true

module Reports
  module Analytics
    # The tables in ClickHouse. Every epoch has a database of its own, so a new
    # start never meets rows of an old one.
    #
    # The same row may be written many times: the topic is read again after a
    # crash, and a shop is loaded while its sales stream in. Rows with the same key
    # are one row (FINAL), the one made last. Every column of a key follows
    # from the ledger, so a row made again always has the same key.
    class Store
      PREFIX = "jwallet_reports_"
      KEEP = "committed Int64 CODEC(Delta, ZSTD), made Int64 CODEC(Delta, ZSTD)"
      WHEN = "merchant_id UUID, at DateTime64(6, 'UTC') CODEC(Delta, ZSTD)"

      # committed: when the ledger had it, in nanoseconds of the database's clock, or 1 for "before the shop was loaded".
      # made: when this row was worked out.
      TABLES = {
        # One for each journal that changed what a shop has, and each payment and refund.
        events: {
          columns: "#{WHEN}, journal_id UUID, currency LowCardinality(String), type LowCardinality(String), " \
                   "method LowCardinality(String), channel LowCardinality(String), location_id UUID, orders UInt8, " \
                   "gross Int64, fee Int64, reward Int64, prepaid Int64, net Int64, #{KEEP}",
          key: "merchant_id, at, journal_id, currency"
        },
        # What was sold, by order, and what was refunded, by journal: `source` is either.
        items: {
          columns: "#{WHEN}, source UUID, currency LowCardinality(String), refunded Bool, kind LowCardinality(String), " \
                   "product_id UUID, name String, detail String, tax_name LowCardinality(String), tax_ppm Int64, " \
                   "channel LowCardinality(String), location_id UUID, quantity Int64, amount Int64, tax Int64, #{KEEP}",
          key: "merchant_id, at, source, currency, refunded, kind, product_id, name, detail, tax_name, tax_ppm"
        },
        # What each journal did to each of a shop's balances.
        changes: {
          columns: "#{WHEN}, journal_id UUID, currency LowCardinality(String), purpose LowCardinality(String), " \
                   "change Int64, #{KEEP}",
          key: "merchant_id, at, journal_id, currency, purpose"
        }
      }.freeze

      # What was written is on the disk when ClickHouse says so. Otherwise a machine that loses power could
      # forget sales that the feed will not send again.
      SAFE = "fsync_after_insert = 1, fsync_part_directory = 1, min_rows_to_fsync_after_merge = 1"
      # A month that nobody wrote to for ten minutes becomes one part, in which no row is there twice.
      # Reading it then takes half as long, because FINAL has nothing to do.
      TIDY = "min_age_to_force_merge_seconds = 600, min_age_to_force_merge_on_partition_only = 1"

      # name => type, as the server reads rows that are sent along with a question.
      def self.structure(table) = TABLES.fetch(table)[:columns].gsub(/ CODEC\([^)]*\)/, "")

      def self.names(table)
        structure(table).scan(/(?:\A|, )(\w+) [A-Z]/).flatten.map(&:to_sym)
      end

      attr_reader :epoch

      def initialize(client, epoch)
        @client = client
        @epoch = epoch
      end

      def table(name) = "#{PREFIX}#{@epoch}.#{name}"

      # Makes the tables and drops those of other epochs.
      def create
        @client.run("CREATE DATABASE IF NOT EXISTS #{PREFIX}#{@epoch}")
        TABLES.each do |name, made|
          @client.run("CREATE TABLE IF NOT EXISTS #{table(name)} (#{made[:columns]}) ENGINE = ReplacingMergeTree(made) " \
                      "PARTITION BY toYYYYMM(at) ORDER BY (#{made[:key]}) SETTINGS #{SAFE}, #{TIDY}")
        end
      end

      # Whether the tables are there. They are only ever made for a new epoch: made again in the
      # middle of one, they would look full and be empty.
      def there?
        found = @client.rows("SELECT count() AS tables FROM system.tables WHERE database = {name:String}",
                             { name: "#{PREFIX}#{@epoch}" })
        found.first[:tables] == TABLES.size
      end

      def drop_others
        names = @client.rows("SELECT name FROM system.databases WHERE startsWith(name, {prefix:String})", { prefix: PREFIX })
        names.map { it[:name] }.each do |name|
          @client.run("DROP DATABASE IF EXISTS #{name} SYNC") if name.delete_prefix(PREFIX).to_i < @epoch
        end
      end

      # rows: {table => rows as JSON, one a line}
      def write(rows)
        rows.each { |name, lines| @client.insert(table(name), lines) unless lines.to_s.empty? }
      end

      # Forgets a shop. Returns when no question sees its old rows any more.
      def forget(merchant_id)
        TABLES.each_key do |name|
          @client.run("DELETE FROM #{table(name)} WHERE merchant_id = {shop:UUID}", { shop: merchant_id },
                      lightweight_deletes_sync: 2)
        end
      end
    end
  end
end
