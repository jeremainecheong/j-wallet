# frozen_string_literal: true

# What a buyer paid shops, by month and shop, and the budgets they set.
#
# A purchase counts in the month it was made, whether it was paid from the
# balance or by saved card. What a shop's reward covered was never the buyer's
# money, and what came back is taken off the month it was spent in, so
# something returned looks as if it was never bought.
#
# A read model, like Wallet::History: it joins the tables of payments and
# orders by SQL.
module Spending
  class InvalidRequest < StandardError; end
  class NotFound < StandardError; end
  class TooMany < StandardError; end

  BUDGETS = Sequel[:wallet][:budgets]
  MERCHANTS = Sequel[:onboarding][:merchants]
  MAX_MONTHS = 12
  MAX_BUDGETS = 50
  MAX_AMOUNT_MINOR = 100_000_000
  TIME_ZONE = %r{\A[A-Za-z0-9_+\-/]{1,64}\z}

  Month = Data.define(:month, :shops) do
    def amount = shops.sum { it[:amount] }
    def purchases = shops.sum { it[:purchases] }
  end

  module_function

  # The last few months, oldest first and this one last, as Month.
  def months(db, wallet_id:, time_zone:, months: 6)
    raise InvalidRequest, "months must be between 1 and #{MAX_MONTHS}" unless months.between?(1, MAX_MONTHS)

    wallet = Wallet.find!(db, wallet_id)
    from = this_month(db, time_zone) << (months - 1)
    rows = Totals.new(db, wallet).since(from, time_zone).group_by { it[:month] }
    (0...months).map { (from >> it).strftime("%Y-%m") }.map { Month.new(month: it, shops: rows.fetch(it, [])) }
  end

  # The wallet's budgets, the one on everything first:
  # {id:, merchant_id:, merchant_name:, amount:}.
  def budgets(db, wallet_id:)
    db[BUDGETS].left_join(MERCHANTS.as(:m), id: :merchant_id).where(wallet_id:)
               .select(Sequel[:budgets][:id], :merchant_id, Sequel[:m][:name].as(:merchant_name), :amount)
               .all.sort_by { it[:merchant_name].to_s }
  end

  # Sets, changes or (with nothing) removes one budget. Safe to repeat.
  def set_budget(db, wallet_id:, amount_minor:, time_zone:, merchant_id: nil)
    raise InvalidRequest, "Enter an amount more than zero" if amount_minor.negative?
    raise InvalidRequest, "A budget can be up to $1,000,000" if amount_minor > MAX_AMOUNT_MINOR

    this_month(db, time_zone)
    Jwallet::Shared::Db.transaction(db) do
      wallet = Wallet.find!(db, wallet_id)
      mine = db[BUDGETS].where(wallet_id:)
      budget = mine.where(merchant_id:)
      next budget.delete if amount_minor.zero?

      know!(db, merchant_id) if merchant_id
      # They are looking at how much is used, so only what comes after this is news.
      terms = { amount: amount_minor, time_zone:, updated_at: Sequel::CURRENT_TIMESTAMP,
                **Check.standing(db, wallet, { merchant_id:, amount: amount_minor, time_zone: }).except(:spent) }
      next if budget.update(**terms).positive?
      raise TooMany, "You can have up to #{MAX_BUDGETS} budgets" if mine.count >= MAX_BUDGETS

      db[BUDGETS].insert(id: SecureRandom.uuid, wallet_id:, merchant_id:, **terms)
    end
  end

  # Looks at the budgets that have waited longest. Returns [looked at, owners told].
  def check_budgets(db, limit: 200)
    waited = Sequel.lit("checked_at < now() - INTERVAL '30 minutes'")
    due = db[BUDGETS].where(waited).order(:checked_at).limit(limit).select_map(:id)
    [due.size, due.count { |id| Check.new(db).call(id) }]
  end

  # The first day of the month it is there.
  def this_month(db, time_zone)
    raise InvalidRequest, "Unknown time zone" unless time_zone.to_s.match?(TIME_ZONE)

    db.get(Sequel.lit("date_trunc('month', now() AT TIME ZONE ?)::DATE", time_zone))
  rescue Sequel::DatabaseError => e
    raise unless e.message.include?("time zone")

    raise InvalidRequest, "Unknown time zone"
  end

  def know!(db, merchant_id)
    return if Jwallet::Shared::Ids.uuid?(merchant_id) && db[MERCHANTS].where(id: merchant_id).any?

    raise NotFound, "shop not found"
  end
  private_class_method :know!
end
