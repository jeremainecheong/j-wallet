# frozen_string_literal: true

require "securerandom"

module Subscriptions
  # What a shop offers. Rows keep their terms for good; only the words and
  # whether people may join can change.
  module Plans
    UNITS = %w[WEEK MONTH YEAR].freeze
    STATUSES = %w[ACTIVE CLOSED ENDED].freeze
    MIN_AMOUNT = 1_00
    MAX_AMOUNT = 10_000_00
    LONGEST = { name: 60, description: 280, includes: 40 }.freeze
    # The longest period is a year: nobody remembers agreeing to anything longer.
    MOST = { "WEEK" => 12, "MONTH" => 12, "YEAR" => 1 }.freeze

    # How often there is more of what a plan includes.
    EVERY = %w[DAY PERIOD].freeze

    module_function

    # Creates a plan once per idempotency key. Returns its row. included is what
    # people get, or nil: {includes: "coffee", includes_count: 1, includes_every: "DAY"}.
    # switchable: offered to members of the shop's other plans.
    def create(db, actor:, key:, merchant_id:, name:, amount:, currency:, period_unit:, period_count: 1, trial_days: 0,
               description: "", included: nil, switchable: false)
      terms = { amount:, currency:, period_unit:, period_count:, trial_days: }
      check!(db, terms)
      values = { merchant_id:, **words(name:, description:), **terms, **included(included),
                 **(switchable ? { switchable: } : {}) }
      id = Jwallet::Shared::Db.transaction(db) do
        Idempotency.run(db, actor:, operation: "subscriptions.plans.create", key:, params: values) do
          Merchants.lock_payable!(db, merchant_id)
          Features.require!("subscriptions", merchant_id)
          id = SecureRandom.uuid
          db[PLANS].insert(id:, code: PaymentLinks.new_code, **values)
          { "id" => id }
        end
      end.fetch("id")
      find!(db, merchant_id:, id:)
    end

    # One shop's own plan. Another shop's is reported as missing.
    def find!(db, merchant_id:, id:)
      row = db[PLANS].where(id:, merchant_id:).first if [id, merchant_id].all? { Jwallet::Shared::Ids.uuid?(it) }
      row or raise NotFound, "plan #{id} not found"
    end

    def find_by_code!(db, code)
      db[PLANS].where(code: code.to_s.downcase).first or raise NotFound, "plan #{code} not found"
    end

    # Newest first. Returns [rows, has_more].
    def list(db, merchant_id:, limit: 10, starting_after: nil)
      limit = 10 if limit.to_i.zero?
      raise InvalidRequest, "limit must be between 1 and 100" unless limit.between?(1, 100)

      scope = db[PLANS].where(merchant_id: Merchants.find!(db, merchant_id)[:id])
      unless starting_after.to_s.empty?
        cursor = find!(db, merchant_id:, id: starting_after)
        scope = scope.where(Sequel.lit("(created_at, id) < (?, ?)", cursor[:created_at], cursor[:id]))
      end
      rows = scope.reverse(:created_at, :id).limit(limit + 1).all
      [rows.first(limit), rows.length > limit]
    end

    # Plan id => its row.
    def by_id(db, ids) = db[PLANS].where(id: ids.uniq).as_hash(:id)

    # Plan id => {status => people on it}.
    def head_counts(db, ids)
      rows = db[TABLE].where(plan_id: ids).exclude(status: %w[JOINING CANCELED]).group_and_count(:plan_id, :status).all
      ids.to_h { |id| [id, rows.select { it[:plan_id] == id }.to_h { [it[:status], it[:count]] }] }
    end

    # Whether the shop has a plan people can use something of.
    def usable?(db, merchant_id) = !db[PLANS].where(merchant_id:).exclude(includes: nil).exclude(status: "ENDED").empty?

    # Changes what is given. An ENDED plan stays ended: its people have been told.
    def update(db, merchant_id:, id:, name: nil, description: nil, status: nil, switchable: nil)
      raise InvalidRequest, "status must be one of #{STATUSES.join(', ')}" unless status.nil? || STATUSES.include?(status)

      find!(db, merchant_id:, id:)
      changes = { **words(name:, description:), status:, switchable: }.compact
      Jwallet::Shared::Db.transaction(db) do
        plan = db[PLANS].where(id:).for_update.first
        raise InvalidRequest, "this plan has ended" if plan[:status] == "ENDED" && ![nil, "ENDED"].include?(status)

        db[PLANS].where(id:).update(changes) unless changes.empty?
        # Run tells everybody on it, a few at a time.
        end_soon(db, id) if status == "ENDED" && plan[:status] != status
      end
      find!(db, merchant_id:, id:)
    end

    # Those on it, and those who were going to it.
    def end_soon(db, id)
      db[TABLE].where(Sequel.|({ plan_id: id }, { next_plan_id: id })).exclude(due_at: nil).update(due_at: Time.now)
    end

    # Whether people can join: the plan is on offer and the shop can take payments now.
    def open?(db, plan)
      plan[:status] == "ACTIVE" && Features.on?("subscriptions", plan[:merchant_id]) &&
        Merchants.find!(db, plan[:merchant_id])[:status] == "ACTIVE" &&
        Onboarding.status(db, plan[:merchant_id])["eligibility"].fetch("accept_payments")["eligible"]
    end

    # Buyers and emails show these, so characters that hide or reorder text do not get in.
    def words(**given)
      words = given.compact.transform_values { it.to_s.gsub(/[\p{Cc}\p{Bidi_Control}]/, " ").squeeze(" ").strip }
      raise InvalidRequest, "name is required" if words[:name] == ""

      words.each do |field, text|
        raise InvalidRequest, "#{field} must be at most #{LONGEST[field]} characters" if text.length > LONGEST[field]
      end
    end

    def included(given)
      return {} if given.nil?

      what = words(includes: given[:includes])
      raise InvalidRequest, "includes is required" if what[:includes].empty?
      raise InvalidRequest, "includes_every must be one of #{EVERY.join(', ')}" unless EVERY.include?(given[:includes_every])

      within!(given, :includes_count, 1..100)
      { **what, **given.slice(:includes_count, :includes_every) }
    end

    def check!(db, terms)
      raise InvalidRequest, "period_unit must be one of #{UNITS.join(', ')}" unless UNITS.include?(terms[:period_unit])

      within!(terms, :amount, MIN_AMOUNT..MAX_AMOUNT)
      within!(terms, :period_count, 1..MOST.fetch(terms[:period_unit]))
      within!(terms, :trial_days, 0..90)
      return if Ledger.supported_currency?(db, terms[:currency])

      raise InvalidRequest, "currency #{terms[:currency]} is not supported"
    end

    def within!(terms, name, range)
      return if terms[name].is_a?(Integer) && range.cover?(terms[name])

      raise InvalidRequest, "#{name} must be between #{range.min} and #{range.max}"
    end
    private_class_method :end_soon, :words, :included, :check!, :within!
  end
end
