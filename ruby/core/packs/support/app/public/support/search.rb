# frozen_string_literal: true

module Support
  # Turns whatever a customer told support into the buyers and shops it could
  # mean. What was typed decides where to look:
  #
  #   a number of ours or Stripe's   what it belongs to, and so whose it is
  #   something with an @            addresses that are it or begin with it,
  #                                  and receipts sent to exactly it
  #   anything else                  people's names, parts of shop names, a
  #                                  shop's own order number, and the
  #                                  beginning of an address
  #
  # Every look-up is an index read with a limit, whatever is typed.
  class Search
    LIMIT = 25
    PER_SOURCE = 10
    TEXT = 2..200
    # Shorter pieces match too much to be a search, and no trigram index helps.
    SHORTEST_PART = 3

    Match = Data.define(:ref, :name, :email, :mode, :stopped, :matched_on, :record)
    Found = Data.define(:ref, :matched_on, :record)

    def initialize(db)
      @db = db
    end

    # Returns [matches, more].
    def call(text)
      text = text.to_s.unicode_normalize(:nfc).gsub(/[[:cntrl:][:space:]]+/, " ").strip
      raise InvalidRequest, "type at least #{TEXT.min} characters" if text.length < TEXT.min
      raise InvalidRequest, "type at most #{TEXT.max} characters" if text.length > TEXT.max

      @more = false
      found = look(text).uniq(&:ref)
      matches = describe(found.first(LIMIT))
      [matches, @more || found.size > LIMIT]
    end

    private

    def look(text)
      return Records.new(@db).by_number(text) if Records.number?(text)
      return by_email(text.downcase) if text.include?("@")

      starts = text.match?(/\A\S{#{SHORTEST_PART},}\z/o) ? by_email(text.downcase) : []
      by_reference(text) + by_person(text) + by_shop_name(text) + starts
    end

    # ---- people ----------------------------------------------------------

    def by_person(text)
      lookups = Jwallet::Shared::NameIndex.default.lookups(text)
      return [] if lookups.empty?

      named = lookups.map { Sequel.lit("name_tokens @> string_to_array(?, ' ')", it.join(" ")) }.reduce(:|)
      buyers = capped(@db[Sequel[:identity][:buyer_profiles]].where(named).order(:buyer_id), :buyer_id)
      shops = capped(@db[Sequel[:onboarding][:people]].where(named).order(:id), :merchant_id)
      refs("buyer", buyers, "name") + refs("merchant", shops, "name")
    end

    # ---- addresses -------------------------------------------------------

    def by_email(text)
      buyers = capped(@db[Sequel[:identity][:buyer_accounts]].where(starts(:email, text)).order(:email), :buyer_id)
      refs("buyer", buyers, "email") + refs("merchant", team_shops(text) + applicants(text), "email") + by_receipt(text)
    end

    # Shops whose dashboard someone with this address may open.
    def team_shops(text)
      team = @db[Sequel[:accounts][:users]].where(starts(:email, text)).order(:email).limit(PER_SOURCE)
      organisations = @db[Sequel[:accounts][:memberships]].where(user_id: team.select(:id)).select(:organisation_id)
      capped(@db[Sequel[:onboarding][:merchants]].where(organisation_id: organisations).order(:created_at), :id)
    end

    # Shops that gave this address when they applied.
    def applicants(text)
      { people: :email, legal_entities: :support_email }.flat_map do |table, column|
        capped(@db[Sequel[:onboarding][table]].where(starts(column, text)).order(column), :merchant_id)
      end
    end

    def starts(column, text) = Sequel.like(column, "#{@db.dataset.escape_like(text)}%")

    # Someone who paid by card without an account: their payments, at the shop.
    def by_receipt(text)
      return [] unless text.include?("@")

      attempts = @db[Sequel[:payments][:payment_attempts]].where(Sequel.function(:lower, :receipt_email) => text)
                                                          .exclude(receipt_email: nil).reverse(:created_at)
      Records.new(@db).of_orders(capped(attempts, :order_id).uniq, matched_on: "receipt_email")
    end

    # ---- shops and their order numbers ------------------------------------

    def by_shop_name(text)
      return [] if text.length < SHORTEST_PART

      merchants = @db[Sequel[:onboarding][:merchants]]
      part = Sequel.ilike(:name, "%#{@db.dataset.escape_like(text)}%")
      refs("merchant", capped(merchants.where(part).order(:name, :id), :id), "shop_name")
    end

    def by_reference(text)
      # The condition on '' is what lets the partial index answer.
      orders = @db[Sequel[:orders][:orders]].where(Sequel.function(:lower, :merchant_reference) => text.downcase)
                                            .exclude(merchant_reference: "").reverse(:created_at)
      Records.new(@db).of_orders(capped(orders, :id), matched_on: "order_reference")
    end

    # ---- shared ----------------------------------------------------------

    def refs(kind, ids, matched_on)
      ids.uniq.map { Found.new(ref: Ref.new(kind:, id: it), matched_on:, record: nil) }
    end

    # Up to PER_SOURCE values, noting when there were others.
    def capped(dataset, column)
      ids = dataset.limit(PER_SOURCE + 1).select_map(column)
      @more ||= ids.size > PER_SOURCE
      ids.first(PER_SOURCE)
    end

    def describe(found)
      ids = found.group_by { it.ref.kind }.transform_values { |of_kind| of_kind.map { it.ref.id } }
      people = Directory.new(@db)
      known = { "buyer" => people.buyers(ids.fetch("buyer", [])), "merchant" => people.merchants(ids.fetch("merchant", [])) }
      found.filter_map do |f|
        facts = known.fetch(f.ref.kind)[f.ref.id] or next
        Match.new(ref: f.ref, matched_on: f.matched_on, record: f.record, **facts)
      end
    end
  end
end
