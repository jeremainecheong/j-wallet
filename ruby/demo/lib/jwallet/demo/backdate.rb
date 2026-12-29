# frozen_string_literal: true

require "time"

module Jwallet
  module Demo
    # Moves every row the builder wrote to its moment in the story. Timeline
    # noted each transaction's now(); a row's timestamps equal the now() of the
    # transactions that wrote them, so the move is an exact lookup.
    class Backdate
      # Dates counted from a row's creation, which move with it.
      RELATIVE = { %w[funds holds release_after] => "created_at", %w[wallet money_requests expires_at] => "created_at",
                   %w[orders till_sales expires_at] => "created_at", %w[orders orders pay_before] => "created_at",
                   %w[orders store_orders pickup_at] => "created_at",
                   %w[rewards members expires_at] => "last_visit_at" }.freeze
      # The outbox is a log of what was published and feeds Kafka, and PostRoom sees to the emails.
      UNTOUCHED = %w[integration.outbox integration.emails integration.demo_inbox integration.idempotency_requests billing.plans
                     identity.sign_in_codes].freeze
      SCHEMAS = %w[accounts billing cases customers deals funds gifts identity integration ledger onboarding orders payments
                   prepaid rewards risk subscriptions wallet].freeze
      MOMENTS = Sequel[:demo][:moments]

      def initialize(admin, log: ->(message) { warn message })
        @admin = admin
        @log = log
      end

      def call(notes, since:)
        load_moments(notes)
        RELATIVE.each { |(schema, table, column), anchor| move_relative("#{schema}.#{table}", column, anchor) }
        strays = columns.sum { |table, column| move(table, column, since) }
        @log.call("demo: #{strays} dates had no exact moment and took the nearest") if strays.positive?
      end

      # Webhook deliveries are written by another service a little later;
      # each belongs to the moment its event happened.
      def date_deliveries
        @admin.run(<<~SQL)
          UPDATE integration.merchant_webhook_deliveries AS d
             SET created_at = m.story, last_attempt_at = m.story + (d.last_attempt_at - d.created_at),
                 delivered_at = m.story + (d.delivered_at - d.created_at)
            FROM (SELECT event_id, created_at AS story FROM integration.outbox) AS m
           WHERE m.event_id = d.event_id AND d.created_at > m.story + '1 hour'
             AND (d.delivered_at IS NOT NULL OR d.last_attempt_at IS NOT NULL)
        SQL
      end

      private

      def load_moments(notes)
        noted = notes.uniq(&:first)
        @walls = noted.map { |wall, story| [Time.parse(wall), story] }.sort_by(&:first)
        @admin.run("TRUNCATE demo.moments")
        noted.each_slice(1000) { |slice| @admin[MOMENTS].import(%i[wall story], slice) }
      end

      def move_relative(table, column, anchor)
        @admin.run("UPDATE #{table} AS t SET #{column} = m.story + (t.#{column} - m.wall) FROM demo.moments AS m " \
                   "WHERE t.#{anchor} = m.wall AND t.#{column} IS NOT NULL")
      end

      # Returns how many rows were written outside a noted transaction.
      def move(table, column, since)
        @admin.run("UPDATE #{table} AS t SET #{column} = m.story FROM demo.moments AS m WHERE t.#{column} = m.wall")
        name = Sequel.lit(table)
        written = @admin.from(name).where(Sequel.identifier(column) => since..Time.now)
        count = written.count
        return 0 if count.zero?

        # The moments are in memory: asking the database for the nearest one of each row took it minutes.
        nearest = written.distinct.select_map(Sequel.identifier(column).as(:wall)).filter_map do |wall|
          index = @walls.bsearch_index { |noted, _| noted > wall } || @walls.size
          [wall, @walls[index - 1].last] if index.positive?
        end
        nearest.each_slice(1000) do |slice|
          values = slice.map { |wall, story| "(#{@admin.literal(wall)}, #{@admin.literal(story)})" }.join(", ")
          @admin.run("UPDATE #{table} AS t SET #{column} = m.story::TIMESTAMPTZ FROM (VALUES #{values}) AS m (wall, story) " \
                     "WHERE t.#{column} = m.wall::TIMESTAMPTZ")
        end
        count
      end

      def columns
        found = @admin[Sequel[:information_schema][:columns]]
                .join(Sequel[:information_schema][:tables], { table_schema: :table_schema,
                                                              table_name: :table_name }, table_alias: :t)
                .where(Sequel[:columns][:table_schema] => SCHEMAS, Sequel[:t][:table_type] => "BASE TABLE")
                .where(Sequel.like(Sequel[:columns][:data_type], "timestamp%"))
                .order(Sequel[:columns][:ordinal_position]) # what starts moves before what ends
                .select_map([Sequel[:columns][:table_schema], Sequel[:columns][:table_name], Sequel[:columns][:column_name]])
        found.filter_map do |schema, table, column|
          next if UNTOUCHED.include?("#{schema}.#{table}") || RELATIVE.key?([schema, table, column])

          ["#{schema}.#{table}", column]
        end
      end
    end
  end
end
