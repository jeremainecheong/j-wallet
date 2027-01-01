# frozen_string_literal: true

require "opentelemetry/exporter/otlp"
require "zlib"

module Jwallet
  module Demo
    # The payments sent through the map (/engineering), and the place every service reports its part of them to: this process
    # stands where an OpenTelemetry collector would. Services are set to trace nothing by themselves (docker-compose.demo.yml),
    # so all that arrives here is about these payments, and anything else is dropped.
    class Trips
      VISITOR = { holds: 6, every: 20 }.freeze
      EVERYBODY = { holds: 30, every: 4 }.freeze
      KEEP = 20
      MOST_BYTES = 2_000_000
      # The rows are read at most this often, however many people are watching.
      LOOK_EVERY = 0.25
      # What may be shown of a span, all of it numbers and codes. The rest stays here.
      FACTS = { "jwallet.event_id" => "event_id", "jwallet.deliveries" => "deliveries", "jwallet.emails" => "emails",
                "jwallet.pushes" => "pushes", "jwallet.cache_hit" => "hit", "http.response.status_code" => "status" }.freeze

      Report = Opentelemetry::Proto::Collector::Trace::V1::ExportTraceServiceRequest
      FAILED = :STATUS_CODE_ERROR

      def initialize(actions:, shared: Demo.shared?)
        @actions = actions
        @visitors = TokenBucket.new(**VISITOR) if shared
        @everybody = TokenBucket.new(**EVERYBODY) if shared
        @lock = Mutex.new
        @trips = {}
        @looked = Hash.new(0)
      end

      # A new Trip with an order to pay, or [who has had enough, seconds to wait].
      def start(way:, visitor:)
        refused = refusal(visitor) and return refused

        trip = Trip.new(way:, order_id: @actions.order(Catalog.shop(Follow::SHOP), *Trip::ITEM))
        @lock.synchronize do
          @trips[trip.id] = trip
          @trips.shift while @trips.size > KEEP
        end
        trip
      end

      # One by its id, or the latest that has arrived everywhere.
      def look(id: nil)
        trip = @lock.synchronize { id ? @trips[id] : @trips.values.rfind(&:arrived?) } or return
        trip.look_again(@actions.db) if due?(trip)
        trip
      end

      # What a service sends: an ExportTraceServiceRequest, as OTLP over HTTP has it.
      def report(body, encoding: nil)
        raise ArgumentError, "too much at once" if body.bytesize > MOST_BYTES

        body = Zlib::GzipReader.new(StringIO.new(body)).read(MOST_BYTES) if encoding == "gzip"
        spans = Report.decode(body.to_s).resource_spans.flat_map { |part| read(part) }
        spans.group_by { it.delete(:trip) }.each { |id, found| @lock.synchronize { @trips[id] }&.add(found) }
      end

      private

      def refusal(visitor)
        wait = @visitors&.wait(visitor).to_i
        return ["visitor", wait] if wait.positive?

        wait = @everybody&.take(:all).to_i
        return ["everybody", wait] if wait.positive?

        @visitors&.take(visitor)
        nil
      end

      def due?(trip)
        return false if trip.over?

        @lock.synchronize do
          now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
          next false if now - @looked[trip.id] < LOOK_EVERY

          @looked.keep_if { |id, _| @trips.key?(id) }
          @looked[trip.id] = now
        end
      end

      def read(part)
        service = part.resource&.attributes&.find { it.key == "service.name" }&.value&.string_value.to_s
        part.scope_spans.flat_map(&:spans).map { |span| short(service, span) }
      end

      def short(service, span)
        { trip: hex(span.trace_id), id: hex(span.span_id), service:, name: span.name[0, 120],
          from: span.start_time_unix_nano / 1000, to: span.end_time_unix_nano / 1000, failed: span.status&.code == FAILED,
          facts: facts(span) }
      end

      def hex(bytes) = bytes.unpack1("H*")

      def facts(span)
        span.attributes.each_with_object({}) do |attribute, found|
          name = FACTS[attribute.key] or next
          value = attribute.value
          found[name] = value.public_send(value.value)
        end
      end
    end
  end
end
