# frozen_string_literal: true

require "json"
require "securerandom"

module Identity
  # Evidence checks: one row per Stripe Identity verification session (or
  # sandbox stand-in), holding only the outcome Stripe reports.
  class Checks
    # Stripe Identity session status => check status. A fresh session is
    # requires_input with no last_error (the buyer has not started); with a
    # last_error the buyer must try again.
    STRIPE_STATUSES = %w[requires_input processing verified canceled].freeze

    def self.view(row, profile)
      {
        "check_id" => row[:id], "status" => row[:status], "provider" => row[:provider],
        "last_error_code" => row[:last_error_code],
        "current" => !profile.nil? && row[:profile_version] == profile[:version],
        "created_at" => row[:created_at]&.utc&.iso8601
      }
    end

    def initialize(db)
      @db = db
    end

    def start(actor:, key:, buyer_id:)
      raise InvalidRequest, "buyer_id must be a UUID" unless Jwallet::Shared::Ids.uuid?(buyer_id)

      check_id = Jwallet::Shared::Db.transaction(@db) do
        Idempotency.run(@db, actor:, operation: "identity.start_verification", key:, params: { buyer_id: }) do
          { "check_id" => open_check(buyer_id, "stripe_identity") }
        end
      end.fetch("check_id")
      request(check_id)
    end

    def record_session(check_id:, session_id:)
      raise InvalidRequest, "session_id must start with vs_" unless session_id.to_s.start_with?("vs_")

      Jwallet::Shared::Db.transaction(@db) do
        check = find!(check_id, lock: true)
        next if check[:provider_ref] == session_id
        raise Conflict, "check #{check_id} already has session #{check[:provider_ref]}" if check[:provider_ref]

        @db[CHECKS].where(id: check_id).update(provider_ref: session_id, updated_at: Sequel::CURRENT_TIMESTAMP)
      end
      request(check_id)
    end

    def apply(snapshot:, observed_at:)
      session_id, status, error_code = normalize(snapshot)
      buyer_id = Jwallet::Shared::Db.transaction(@db) do
        check = @db[CHECKS].where(provider_ref: session_id).for_update.first or
          raise InvalidRequest, "no check has verification session #{session_id}"
        update(check, status, error_code, observed_at) unless stale?(check, observed_at)
        check[:buyer_id]
      end
      Identity.status(@db, buyer_id)
    end

    def verify_for_test(actor:, key:, buyer_id:)
      raise InvalidRequest, "buyer_id must be a UUID" unless Jwallet::Shared::Ids.uuid?(buyer_id)

      Jwallet::Shared::Db.transaction(@db) do
        Idempotency.run(@db, actor:, operation: "identity.verify_for_test", key:, params: { buyer_id: }) do
          unless @db[PROFILES].where(buyer_id:).any?
            Profile.save(@db, buyer_id:, first_name: "Test", last_name: "Buyer", country: "US")
          end
          unless Decision.evaluate(@db, buyer_id).first == "VERIFIED"
            check_id = open_check(buyer_id, "sandbox")
            @db[CHECKS].where(id: check_id).update(status: "VERIFIED", observed_at: Sequel::CURRENT_TIMESTAMP,
                                                   updated_at: Sequel::CURRENT_TIMESTAMP)
            Decision.decide!(@db, buyer_id)
          end
          { "buyer_id" => buyer_id }
        end
      end
      Identity.status(@db, buyer_id)
    end

    # What the workflow needs to create or resume the Stripe session.
    def request(check_id)
      check = find!(check_id)
      {
        "check_id" => check[:id], "buyer_id" => check[:buyer_id], "idempotency_key" => check[:create_key],
        "session_id" => check[:provider_ref], "status" => check[:status]
      }
    end

    private

    # Returns the open check for the buyer's current profile, or opens one.
    # One open check at a time keeps one Stripe session per attempt.
    def open_check(buyer_id, provider)
      profile = @db[PROFILES].where(buyer_id:).for_update.first or
        raise Conflict, "buyer #{buyer_id} must submit a profile before verifying"
      raise Conflict, "buyer #{buyer_id} is already verified" if Decision.evaluate(@db, buyer_id).first == "VERIFIED"

      open = @db[CHECKS].where(buyer_id:, provider:, profile_version: profile[:version], status: OPEN_CHECK_STATUSES)
                        .order(Sequel.desc(:created_at)).get(:id)
      return open if open

      id = SecureRandom.uuid
      @db[CHECKS].insert(id:, buyer_id:, profile_version: profile[:version], provider:, create_key: "identity-check-#{id}")
      Identity.emit(@db, buyer_id, "buyer.verification_started", check_id: id, provider:)
      id
    end

    def update(check, status, error_code, observed_at)
      # A verified session never goes back at Stripe; a late snapshot that
      # says otherwise is not trusted to undo the decision.
      status = "VERIFIED" if check[:status] == "VERIFIED"
      @db[CHECKS].where(id: check[:id]).update(status:, last_error_code: error_code, observed_at:,
                                               updated_at: Sequel::CURRENT_TIMESTAMP)
      Decision.decide!(@db, check[:buyer_id])
      return if status == check[:status]

      Identity.emit(@db, check[:buyer_id], "buyer.verification_updated",
                    check_id: check[:id], status:, previous_status: check[:status], last_error_code: error_code)
    end

    def stale?(check, observed_at) = check[:observed_at] && check[:observed_at] >= observed_at

    def normalize(snapshot)
      raise InvalidRequest, "snapshot must be an object" unless snapshot.is_a?(Hash)

      s = JSON.parse(JSON.generate(snapshot))
      raise InvalidRequest, "snapshot id must be a verification session id" unless s["id"].to_s.start_with?("vs_")
      raise InvalidRequest, "unknown session status #{s['status']}" unless STRIPE_STATUSES.include?(s["status"])

      error_code = s.dig("last_error", "code")
      [s["id"], status_of(s["status"], error_code), error_code]
    end

    def status_of(stripe_status, error_code)
      case stripe_status
      when "requires_input" then error_code ? "REQUIRES_INPUT" : "PENDING"
      when "processing" then "PROCESSING"
      when "verified" then "VERIFIED"
      else "CANCELED"
      end
    end

    def find!(check_id, lock: false)
      raise NotFound, "check #{check_id} not found" unless Jwallet::Shared::Ids.uuid?(check_id)

      ds = @db[CHECKS].where(id: check_id)
      (lock ? ds.for_update.first : ds.first) or raise NotFound, "check #{check_id} not found"
    end
  end
end
