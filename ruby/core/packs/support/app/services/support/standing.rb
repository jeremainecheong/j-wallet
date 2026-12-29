# frozen_string_literal: true

module Support
  # Where a customer stands now: who they are, what they hold and what they
  # may do.
  class Standing
    SHOP_BUCKETS = %i[available pending held reserved].freeze

    def initialize(db)
      @db = db
    end

    def call(ref)
      facts = exists!(ref)
      specific = ref.kind == "buyer" ? buyer(ref.id) : merchant(ref.id)
      Customer.new(ref:, name: facts[:name], email: facts[:email], details_hidden: false, may_act: false, **specific)
    end

    # The customer's name and address, or NotFound.
    def exists!(ref)
      directory = Directory.new(@db)
      known = ref.kind == "buyer" ? directory.buyers([ref.id]) : directory.merchants([ref.id])
      known[ref.id] or raise NotFound, "#{ref.kind} #{ref.id} not found"
    end

    private

    def buyer(id)
      status = Identity.status(@db, id)
      account = @db[Sequel[:identity][:buyer_accounts]].where(buyer_id: id).first
      wallets = @db[Wallet::WALLETS].where(owner_id: id).order(:currency).all
      stops = Identity.active_restrictions(@db, id)
      products = Identity::PRODUCTS.map { |name| product(name, stops, needs(status["tier"], name)) }
      { joined_at: account&.fetch(:created_at) || wallets.map { it[:created_at] }.min,
        last_seen_at: account&.fetch(:last_sign_in_at), verification: status["tier"],
        country: status.dig("profile", "country").to_s, mode: "", people: [], products:,
        balances: wallets.map { ["wallet", Wallet.balance(@db, it[:id])] } + savings(wallets) + debts(wallets) }
    end

    # In total only: people name their pots after private things.
    def savings(wallets)
      totals = wallets.map { Savings.overview(@db, wallet_id: it[:id]) }.select { it.total.positive? }
      totals.map { ["savings", Jwallet::Shared::Money.new(amount_minor: it.total, currency: it.currency)] }
    end

    # What they owe us, because a bank took a top-up back after it was spent.
    def debts(wallets)
      wallets.filter_map do |wallet|
        owed = Wallet::Owed.amount(@db, wallet[:id])
        ["owed", Jwallet::Shared::Money.new(amount_minor: owed, currency: wallet[:currency])] if owed.positive?
      end
    end

    # A buyer who has not said who they are may add money but not send it.
    def needs(tier, product) = tier == "UNVERIFIED" && product == "send_money" ? ["verification_required"] : []

    def merchant(id)
      status = Onboarding.status(@db, id)
      row = Merchants.find!(@db, id)
      stops = Onboarding.active_restrictions(@db, id)
      products = status["eligibility"].map do |name, decision|
        product(name, stops, decision["reasons"].reject { it.start_with?("restricted:") })
      end
      people = team(row[:organisation_id]) + applicants(id)
      { joined_at: row[:created_at], last_seen_at: last_sign_in(row[:organisation_id]),
        verification: status["verification_status"],
        country: @db[Onboarding::LEGAL_ENTITIES].where(merchant_id: id).get(:country).to_s, mode: row[:mode],
        people: people.uniq(&:email), products:, balances: shop_balances(id) }
    end

    # restrictions: the active ones on anything; reasons: what else is in the way.
    def product(name, restrictions, reasons)
      stops = restrictions.select { it[:product] == name }.map do |row|
        Stop.new(id: row[:id], reason: row[:reason], note: row[:note], stopped_by: staff.fetch(row[:created_by], ""),
                 stopped_at: row[:created_at])
      end
      Product.new(name:, allowed: stops.empty? && reasons.empty?, reasons:, stops:)
    end

    def staff = @staff ||= Operators.list(@db).to_h { [it[:id], it[:name]] }

    def shop_balances(id)
      accounts = @db[Ledger::ACCOUNTS].where(owner_type: "merchant", owner_id: id)
      currencies = accounts.distinct.order(:currency).select_map(:currency)
      currencies.flat_map do |currency|
        held = Funds.balances(@db, id, currency)
        SHOP_BUCKETS.map do |bucket|
          [bucket.to_s, Jwallet::Shared::Money.new(amount_minor: held.fetch(bucket), currency:)]
        end + rewards(id, currency)
      end
    end

    # The shop's own money, put aside for what its regulars have earned.
    def rewards(id, currency)
      set_aside = Funds.bucket_balance(@db, id, Rewards::ACCOUNT, currency)
      set_aside.zero? ? [] : [["rewards", Jwallet::Shared::Money.new(amount_minor: set_aside, currency:)]]
    end

    def team(organisation_id)
      return [] unless organisation_id

      members(organisation_id).order(Sequel[:memberships][:created_at]).select(:name, :email, :role)
                              .map { Person.new(name: it[:name], email: it[:email], role: it[:role]) }
    end

    # The people named in the application, who may not use the dashboard.
    def applicants(merchant_id)
      @db[Onboarding::PEOPLE].where(merchant_id:).order(:created_at).map do |row|
        Person.new(name: Names.read("people", row[:id], row), email: row[:email], role: row[:relationship].upcase)
      end
    end

    def last_sign_in(organisation_id) = organisation_id && members(organisation_id).max(:last_sign_in_at)

    def members(organisation_id)
      @db[Sequel[:accounts][:memberships]].join(Sequel[:accounts][:users], id: :user_id).where(organisation_id:)
    end
  end
end
