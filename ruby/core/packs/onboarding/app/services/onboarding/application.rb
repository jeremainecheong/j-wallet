# frozen_string_literal: true

require "securerandom"

module Onboarding
  # Records a merchant's application in one transaction: legal entity,
  # representative, other people, requested capabilities, and the
  # connected-account row whose durable key makes the Stripe create run once.
  class Application
    OPERATION = "onboarding.submit_application"
    EMAIL = /\A[^@\s]+@[^@\s]+\.[^@\s]+\z/

    def initialize(db)
      @db = db
    end

    def call(actor:, key:, application:)
      app = normalize(application)
      Merchants.find!(@db, app["merchant_id"])

      Jwallet::Shared::Db.transaction(@db) do
        Idempotency.run(@db, actor:, operation: OPERATION, key:, params: app) do
          record(app)
          { "merchant_id" => app["merchant_id"], "status" => "ACCOUNT_PENDING" }
        end
      end
    end

    private

    def record(app)
      merchant_id = app["merchant_id"]
      raise AlreadySubmitted, "merchant #{merchant_id} has already applied" if @db[LEGAL_ENTITIES].where(merchant_id:).any?

      @db[LEGAL_ENTITIES].insert(merchant_id:,
                                 **app.slice("business_type", "legal_name", "country", "support_email").transform_keys(&:to_sym))
      insert_person(merchant_id, "representative", app["representative"])
      app["people"].each { |person| insert_person(merchant_id, person["relationship"], person) }
      app["capabilities"].each { |capability| @db[CAPABILITY_REQUESTS].insert(merchant_id:, capability:) }
      @db[ACCOUNTS].insert(merchant_id:, create_key: "merchant-#{merchant_id}-connected-account")
      Onboarding.emit(@db, merchant_id, "merchant.onboarding_submitted", capabilities: app["capabilities"])
    rescue Sequel::UniqueConstraintViolation
      raise AlreadySubmitted, "merchant #{merchant_id} has already applied"
    end

    def insert_person(merchant_id, relationship, person)
      id = SecureRandom.uuid
      # Names are encrypted in the database. The address is not: the mailer writes to it.
      names = %w[first_name last_name].to_h do |name|
        [name.to_sym, Jwallet::Shared::FieldCipher.default.encrypt(person[name], context: "people.#{name}:#{id}")]
      end
      # So that support can find them by a name nobody can read here.
      name_tokens = Jwallet::Shared::NameIndex.default.column(*person.values_at("first_name", "last_name"))
      @db[PEOPLE].insert(id:, merchant_id:, relationship:, email: person["email"], name_tokens:, **names)
    end

    def normalize(input)
      app = stringify(input)
      merchant_id = app["merchant_id"].to_s
      raise InvalidRequest, "merchant_id must be a UUID" unless Jwallet::Shared::Ids.uuid?(merchant_id)

      {
        "merchant_id" => merchant_id,
        "business_type" => one_of(app["business_type"], BUSINESS_TYPES, "business_type"),
        "legal_name" => present(app["legal_name"], "legal_name"),
        "country" => country(app["country"]),
        "support_email" => email(app["support_email"], "support_email"),
        "representative" => person(app["representative"], "representative"),
        "people" => Array(app["people"]).map do |p|
          person(p, "people[]").merge("relationship" => one_of(p["relationship"], RELATIONSHIPS, "relationship"))
        end,
        "capabilities" => capabilities(app["capabilities"])
      }
    end

    def person(input, field)
      raise InvalidRequest, "#{field} is required" unless input.is_a?(Hash)

      { "first_name" => present(input["first_name"], "#{field}.first_name"),
        "last_name" => present(input["last_name"], "#{field}.last_name"),
        "email" => email(input["email"], "#{field}.email") }
    end

    def capabilities(input)
      requested = Array(input).map(&:to_s)
      unknown = requested - CAPABILITIES
      raise InvalidRequest, "unknown capabilities: #{unknown.join(', ')}" if unknown.any?

      (requested | REQUIRED_CAPABILITIES).sort
    end

    def one_of(value, allowed, field)
      raise InvalidRequest, "#{field} must be one of #{allowed.join(', ')}" unless allowed.include?(value.to_s)

      value.to_s
    end

    def present(value, field)
      raise InvalidRequest, "#{field} is required" if value.to_s.strip.empty?

      value.to_s.strip
    end

    def country(value)
      raise InvalidRequest, "country must be a 2-letter ISO code" unless value.to_s.match?(/\A[A-Z]{2}\z/)

      value.to_s
    end

    def email(value, field)
      raise InvalidRequest, "#{field} must be an email address" unless value.to_s.match?(EMAIL)

      value.to_s.strip.downcase
    end

    def stringify(value)
      case value
      when Hash then value.to_h { |k, v| [k.to_s, stringify(v)] }
      when Array then value.map { |v| stringify(v) }
      else value
      end
    end
  end
end
