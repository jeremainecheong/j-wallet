# frozen_string_literal: true

module Identity
  # The buyer's own statements about themselves. Only what a check verifies
  # and what limits depend on: no date of birth, address or document numbers.
  module Profile
    NAMES = %i[first_name last_name].freeze
    NAME = /\A[[:alpha:]][[:alpha:] .'-]{0,99}\z/

    module_function

    def validate!(buyer_id:, first_name:, last_name:, country:)
      raise InvalidRequest, "buyer_id must be a UUID" unless Jwallet::Shared::Ids.uuid?(buyer_id)

      first_name = first_name.to_s.strip
      last_name = last_name.to_s.strip
      country = country.to_s.strip.upcase
      raise InvalidRequest, "first_name must be 1 to 100 letters" unless NAME.match?(first_name)
      raise InvalidRequest, "last_name must be 1 to 100 letters" unless NAME.match?(last_name)
      raise InvalidRequest, "country must be a 2-letter ISO code" unless country.match?(/\A[A-Z]{2}\z/)

      { buyer_id:, first_name:, last_name:, country: }
    end

    # Inserts the profile, or updates it and bumps its version when a fact
    # changed. Then recomputes the buyer's tier. Must run inside a transaction.
    def save(db, buyer_id:, first_name:, last_name:, country:)
      facts = { first_name:, last_name:, country: }
      current = db[PROFILES].where(buyer_id:).for_update.first
      if current.nil?
        db[PROFILES].insert(buyer_id:, **sealed(buyer_id, facts))
        Identity.emit(db, buyer_id, "buyer.profile_submitted", country:)
      elsif facts != opened(current)
        db[PROFILES].where(buyer_id:).update(**sealed(buyer_id, facts), version: Sequel[:version] + 1, updated_at: Sequel::CURRENT_TIMESTAMP)
        Identity.emit(db, buyer_id, "buyer.profile_changed", country:, version: current[:version] + 1)
      end
      Decision.decide!(db, buyer_id)
    end

    def view(row)
      opened(row).transform_keys(&:to_s).merge("version" => row[:version])
    end

    # Names are encrypted in the database; the country, which limits depend
    # on, is not.
    def sealed(buyer_id, facts)
      row = facts.to_h do |name, value|
        [name, NAMES.include?(name) ? cipher.encrypt(value, context: context(name, buyer_id)) : value]
      end
      # So that support can find the buyer by a name nobody can read here.
      row.merge(name_tokens: Jwallet::Shared::NameIndex.default.column(*facts.values_at(*NAMES)))
    end

    def opened(row)
      names = NAMES.to_h { |name| [name, cipher.read(row[name], context: context(name, row[:buyer_id]))] }
      { **names, country: row[:country] }
    end

    def context(name, buyer_id) = "buyer_profiles.#{name}:#{buyer_id.downcase}"
    def cipher = Jwallet::Shared::FieldCipher.default
    private_class_method :sealed, :opened, :context, :cipher
  end
end
