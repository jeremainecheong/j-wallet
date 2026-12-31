# frozen_string_literal: true

require "grpc/health/checker"
require "jwallet/shared"
require "jwallet/telemetry"

module Jwallet
  module Core
    # Says whether this copy of core is in the region that leads the ledger, as
    # a gRPC health service of its own: SERVICE is SERVING there and nowhere
    # else. A load balancer in front of several regions sends people there
    # (docs/architecture/0035).
    #
    # Every region gives right answers. But a payment asks the database a dozen
    # things one after the other, and from another region each of them is a trip
    # abroad. So when a lost region comes back, people should return to it only
    # once the leaders have, a minute or two later.
    #
    # Does nothing on a database without regions, which is every one but those
    # where db/regions.sql was run: core is always near there.
    class NearData
      SERVICE = "jwallet.core.v1.near"
      EVERY = 1.0
      # One quiet moment of the database is no reason to send everybody abroad.
      PATIENCE = 3
      # One row that need not exist of each table a payment writes to. Who leads
      # it is one question, however large the table.
      ZERO = "00000000-0000-0000-0000-000000000000"
      ROWS = { "ledger.balances" => "'#{ZERO}'", "ledger.journals" => "'#{ZERO}'", "ledger.postings" => "'#{ZERO}', '#{ZERO}'",
               "orders.orders" => "'#{ZERO}'", "payments.payments" => "'#{ZERO}'",
               "integration.idempotency_requests" => "'', '', ''" }.freeze
      # The read at the end needs a leader that the others still follow. A
      # region that is cut off may go on believing that it leads, and waits here.
      SQL = <<~SQL.freeze
        SELECT gateway_region() AS here, ARRAY[#{ROWS.map do |table, key|
          "(SELECT lease_holder_locality FROM [SHOW RANGE FROM TABLE #{table} FOR ROW (#{key})])"
        end.join(', ')}] AS leaders, (SELECT count(*) FROM (SELECT 1 FROM ledger.balances LIMIT 1)) AS read
      SQL
      # Its own connection: when everybody waits for one of core's, that says
      # nothing about regions. And ahead of other work in a busy database.
      SETTINGS = ["SET statement_timeout = '1s'", "SET default_transaction_quality_of_service = 'critical'"].freeze

      def self.start(health, url: ENV.fetch("DATABASE_URL"))
        new(health, -> { Shared::Db.connect(url, max_connections: 1, connect_sqls: SETTINGS) }).tap(&:start)
      end

      def initialize(health, connect)
        @health = health
        @connect = connect
        @doubts = 0
        say(false)
      end

      def start
        Thread.new do
          loop do
            break if check == :no_regions

            sleep(EVERY)
          end
        end
      end

      # One look: true, false, or :no_regions.
      def check
        near = look
        @doubts = near ? 0 : @doubts + 1
        say(true) if near
        say(false) if @doubts >= PATIENCE
        near
      end

      private

      def look
        return :no_regions unless regions?

        row = @db.fetch(SQL).first
        row[:leaders].delete_prefix("{").delete_suffix("}").scan(/region=([^,"]+)/).flatten.then do |leaders|
          leaders.size == ROWS.size && leaders.all?(row[:here])
        end
      rescue StandardError => e
        Telemetry.logger.warn(event: "near_data.unknown", error: e.class.name, message: e.message.lines.first&.strip) if @near
        false
      end

      # Asked until there is an answer, and never again after that.
      def regions?
        @db ||= @connect.call
        @regions = @db.fetch("SELECT count(*) AS n FROM [SHOW REGIONS FROM DATABASE]").first[:n].positive? if @regions.nil?
        @regions
      end

      def say(near)
        return if near == @near

        Telemetry.logger.info(event: "near_data.changed", near:) unless @near.nil?
        @near = near
        status = Grpc::Health::V1::HealthCheckResponse::ServingStatus
        @health.set_status_for_services(near ? status::SERVING : status::NOT_SERVING, "", SERVICE)
      end
    end
  end
end
