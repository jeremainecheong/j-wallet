# frozen_string_literal: true

require "securerandom"

module Jwallet
  module WebhookDispatcher
    # A merchant's webhook endpoints: where to send events, which types, and
    # the secret that signs them.
    module Endpoints
      class NotFound < StandardError; end
      class InvalidRequest < StandardError; end

      EVENT_TYPE = /\A(\*|[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+)\z/
      STATUSES = %w[PENDING SUCCEEDED FAILED CANCELLED].freeze
      MAX_ATTEMPTS_SHOWN = 50

      module_function

      # Registers an endpoint. Returns it as a Hash including the signing
      # secret, which is the only time the secret is returned.
      def create(db, merchant_id:, url:, enabled_events: ["*"], livemode: false, config: WebhookDispatcher.config)
        raise InvalidRequest, "merchant_id must be a UUID" unless Event.uuid?(merchant_id)

        uri = UrlGuard.parse!(url, allow_http: config.allow_http)
        events = validate_events!(enabled_events)
        secret = "whsec_#{SecureRandom.hex(32)}"
        id = SecureRandom.uuid
        db[Tables::ENDPOINTS].insert(id:, merchant_id:, url: uri.to_s, secret: seal(id, secret), livemode:,
                                     enabled_events: Sequel.pg_array(events, :text))
        to_h(find!(db, id)).merge("secret" => secret)
      rescue UrlGuard::Rejected => e
        raise InvalidRequest, e.message
      rescue Sequel::ForeignKeyConstraintViolation
        raise NotFound, "merchant #{merchant_id} not found"
      end

      # The signing secret as stored, and back.
      def seal(id, secret) = WebhookDispatcher.secrets.encrypt(secret, context: secret_context(id))
      def reveal(id, stored) = WebhookDispatcher.secrets.read(stored, context: secret_context(id))
      def secret_context(id) = "merchant_webhook_endpoints.secret:#{id}"

      def find!(db, endpoint_id)
        raise NotFound, "endpoint #{endpoint_id} not found" unless Event.uuid?(endpoint_id)

        db[Tables::ENDPOINTS].where(id: endpoint_id).first or raise NotFound, "endpoint #{endpoint_id} not found"
      end

      # Like find!, but another merchant's endpoint is reported as missing, so
      # ids cannot be probed.
      def find_owned!(db, merchant_id:, endpoint_id:)
        endpoint = find!(db, endpoint_id)
        raise NotFound, "endpoint #{endpoint_id} not found" unless endpoint[:merchant_id] == merchant_id.to_s.downcase

        endpoint
      end

      # The endpoint's deliveries, newest first. starting_after is the last
      # event id of the previous page. Returns [rows, has_more].
      def deliveries(db, endpoint_id, limit: 20, starting_after: nil, status: nil)
        limit = limit.clamp(1, 100)
        scope = db[Tables::DELIVERIES].where(endpoint_id:)
        scope = scope.where(status: status!(status)) unless status.to_s.empty?
        unless starting_after.to_s.empty?
          cursor = Event.uuid?(starting_after) && find_delivery(db, endpoint_id, starting_after)
          raise InvalidRequest, "event #{starting_after} was not delivered to this endpoint" unless cursor

          scope = scope.where(Sequel.lit("(created_at, event_id) < (?, ?)", cursor[:created_at], cursor[:event_id]))
        end
        rows = scope.reverse(:created_at, :event_id).limit(limit + 1).all
        [rows.first(limit), rows.length > limit]
      end

      def status!(status)
        STATUSES.find { it == status.to_s.upcase } or
          raise InvalidRequest, "status must be one of #{STATUSES.map(&:downcase).join(', ')}"
      end

      def find_delivery(db, endpoint_id, event_id)
        db[Tables::DELIVERIES].where(endpoint_id:, event_id:).first
      end

      # One delivery and what its latest attempts met: [row, attempts].
      def delivery!(db, endpoint_id, event_id)
        row = Event.uuid?(event_id) && find_delivery(db, endpoint_id, event_id)
        raise NotFound, "event #{event_id} was not sent to this endpoint" unless row

        [row, db[Tables::ATTEMPTS].where(endpoint_id:, event_id:).reverse(:attempt).limit(MAX_ATTEMPTS_SHOWN).all]
      end

      def list(db, merchant_id:)
        db[Tables::ENDPOINTS].where(merchant_id:).order(:created_at).map { |row| to_h(row) }
      end

      def active_count(db, merchant_id:)
        Event.uuid?(merchant_id) ? db[Tables::ENDPOINTS].where(merchant_id:, status: "ENABLED").count : 0
      end

      # Stops new deliveries to the endpoint and cancels pending ones. Past
      # deliveries and attempts are kept.
      def disable(db, endpoint_id)
        Jwallet::Shared::Db.transaction(db) do
          find!(db, endpoint_id)
          db[Tables::ENDPOINTS].where(id: endpoint_id)
                               .update(status: "DISABLED", updated_at: Sequel::CURRENT_TIMESTAMP)
          db[Tables::DELIVERIES].where(endpoint_id:, status: "PENDING")
                                .update(status: "CANCELLED", last_error: "endpoint disabled")
        end
        to_h(find!(db, endpoint_id))
      end

      # Active endpoints of these merchants, whatever events they want.
      def enabled(db, merchant_ids)
        db[Tables::ENDPOINTS].where(merchant_id: merchant_ids, status: "ENABLED").all
      end

      def wants?(endpoint, event_type)
        events = endpoint[:enabled_events].to_a
        events.include?("*") || events.include?(event_type)
      end

      def validate_events!(events)
        events = Array(events).map(&:to_s).uniq
        raise InvalidRequest, "enabled_events must not be empty" if events.empty?

        bad = events.grep_v(EVENT_TYPE)
        raise InvalidRequest, "invalid event types: #{bad.join(', ')}" unless bad.empty?

        events
      end

      def to_h(row)
        {
          "id" => row[:id], "merchant_id" => row[:merchant_id], "url" => row[:url],
          "enabled_events" => row[:enabled_events].to_a, "status" => row[:status],
          "livemode" => row[:livemode], "created_at" => row[:created_at]
        }
      end
    end
  end
end
