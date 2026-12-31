# frozen_string_literal: true

# Reports: what a shop's sales came to, by the shop's own clock.
#
# Every figure is worked out from the ledger: finished days and hours once, into
# the reports schema, and the last hour each time somebody asks, by the same
# sums. Money never waits for a report, and a report never disagrees with the balance.
module Reports
  SHOPS = Sequel[:reports][:shops]
  HOURS = Sequel[:reports][:hours]
  ITEMS = Sequel[:reports][:items]
  ACCOUNTS = Sequel[:reports][:accounts]

  # A little over three years.
  LONGEST = 1_100
  CHANNELS = %w[TILL STORE LINK INVOICE SUBSCRIPTION ONLINE].freeze
  # How long a reader waits for days that were never worked out. What is not
  # ready by then is worked out for that reader alone.
  READER_SECONDS = 2.0
  PAGE = 2_000
  ITEM_LIMIT = 100
  MOST_ITEMS = 10_000
  # The location of a sale at none.
  NOWHERE = "00000000-0000-0000-0000-000000000000"

  class InvalidRequest < StandardError; end
  class DoesNotAddUp < StandardError; end

  module_function

  # The sales report of the days from..to, next to compare_from..compare_to when
  # given. The last day of the comparison stops at the time of day it is now
  # while the report's own last day is today. location_id, channel and currency
  # narrow it down. See Sales for the shape; adds the days and the shop's clock.
  def sales(db, merchant_id:, from:, to:, compare_from: nil, compare_to: nil, currency: nil, item_limit: ITEM_LIMIT, **filters)
    merchant_id = Merchants.find!(db, merchant_id)[:id]
    check_filters!(**filters)
    Source.open(db, merchant_id) do |source|
      sales_from(source, db, merchant_id, from:, to:, compare_from:, compare_to:, currency:, item_limit:, **filters)
    end
  end

  # A statement of the days from..to: what jwallet held for the shop before and
  # after them, by account, and the sales report of the days in between. They
  # add up, or it raises: opening + kept - payouts = closing.
  def statement(db, merchant_id:, from:, to:, currency: nil)
    merchant_id = Merchants.find!(db, merchant_id)[:id]
    Source.open(db, merchant_id) do |source|
      report = sales_from(source, db, merchant_id, from:, to:, currency:)
      from, to, currency = report.values_at(:from, :to, :currency)
      ends = Statement.ends(source.span(from: Statement::BEGINNING, to:, currency:), from:)
      totals = report[:totals]
      # Money goes on moving while today is added up, unless it is all as of one moment.
      if (source.still? || to < report[:today]) && ends[:opening] + totals[:kept] - totals[:payouts] != ends[:closing]
        raise DoesNotAddUp, "the statement of #{merchant_id} for #{from} to #{to} does not add up"
      end

      report.merge(ends)
    end
  end

  # The days from..to as entries for a bookkeeping program, one a DAY or one
  # for the MONTH; see Journal.
  def journal(db, merchant_id:, from:, to:, by: "DAY", currency: nil)
    raise InvalidRequest, "by must be DAY or MONTH" unless %w[DAY MONTH].include?(by)

    merchant_id = Merchants.find!(db, merchant_id)[:id]
    check_days!(from, to)
    currency ||= currencies(db, merchant_id).first
    Source.open(db, merchant_id) do |source|
      { entries: Journal.new(source.span(from:, to: [to, source.today].min, currency:), by:).call, currency: }
    end
  end

  # {time_zone:, today:}: what day it is at the shop.
  def calendar(db, merchant_id) = Rollup.state(db, Merchants.find!(db, merchant_id)[:id]).slice(:time_zone, :today)

  # Every payment, refund, dispute, payout and other change of the days from..to,
  # oldest first. A page covers a stretch of about size changes to the shop's
  # balances, so it holds that many entries or fewer, perhaps none; go on until
  # next is nil. after is the last page's next. Returns {entries: [rows], next:, time_zone:}.
  def entries(db, merchant_id:, from:, to:, after: nil, size: PAGE)
    merchant_id = Merchants.find!(db, merchant_id)[:id]
    check_days!(from, to)
    zone = Rollup.state(db, merchant_id)[:time_zone]
    ends = Rollup.starts(db, to + 1, zone)
    starts = [Rollup.starts(db, from, zone), after && time!(after)].compact.max
    upto = db.fetch(Sums::PAGE_ENDS, merchant_id:, starts:, ends:, size:).get(:created_at)
    upto &&= upto + Rational(1, 1_000_000)
    { entries: db.fetch(Sums::ENTRIES, merchant_id:, zone:, starts:, ends: upto || ends).all, time_zone: zone,
      next: upto&.utc&.iso8601(6) }
  end

  # Works out the finished days of shops that are behind, the ones longest
  # behind first, for up to the given seconds. Returns how many it worked at: 0 when nothing is left to do.
  def sweep(db, seconds: 20.0)
    stop_at = Process.clock_gettime(Process::CLOCK_MONOTONIC) + seconds
    db.fetch(BEHIND_SQL).all.count do |shop|
      left = stop_at - Process.clock_gettime(Process::CLOCK_MONOTONIC)
      left.positive? && Rollup.new(db, shop[:id], hours: shop[:watched]).call(seconds: left) != false
    end
  end

  # What the stored days say the shop's accounts hold, against the ledger, up to
  # the last stored day. Returns the ones that differ: [] when all is well.
  def differences(db, merchant_id)
    state = Rollup.state(db, merchant_id)
    return [] unless state[:built_through]

    ends = Rollup.starts(db, state[:built_through] + 1, state[:time_zone])
    db.fetch(DIFFERENCES_SQL, merchant_id:, ends:, through: state[:built_through]).all
  end

  # Shops whose reports were read since yesterday also have today's hours made for them.
  BEHIND_SQL = <<~SQL.freeze
    SELECT m.id, COALESCE(s.read_at > now() - INTERVAL '1 day', false) AS watched
      FROM onboarding.merchants AS m LEFT JOIN reports.shops AS s ON s.merchant_id = m.id
     WHERE (s.merchant_id IS NULL OR s.built_through IS NULL OR s.time_zone <> m.time_zone OR s.version <> #{Rollup::VERSION}
            OR s.built_through < ((now() - INTERVAL '#{Rollup::SETTLE}') AT TIME ZONE m.time_zone)::DATE - 1
            OR (s.read_at > now() - INTERVAL '1 day' AND s.today_to < now() - INTERVAL '75 minutes'))
       AND EXISTS (SELECT 1 FROM ledger.ledger_accounts AS a WHERE a.owner_type = 'merchant' AND a.owner_id = m.id)
     ORDER BY s.updated_at NULLS FIRST LIMIT 500
  SQL

  # Each account against its own days, and all accounts against the report's net.
  DIFFERENCES_SQL = <<~SQL
    WITH ledger AS (
      SELECT a.currency, a.purpose, sum(p.amount)::INT8 AS amount
        FROM ledger.ledger_accounts AS a
        INNER LOOKUP JOIN ledger.postings AS p ON p.ledger_account_id = a.id AND p.created_at < :ends
       WHERE a.owner_type = 'merchant' AND a.owner_id = :merchant_id GROUP BY 1, 2),
    days AS (
      SELECT currency, purpose, sum(change)::INT8 AS amount FROM reports.accounts
       WHERE merchant_id = :merchant_id AND day <= :through GROUP BY 1, 2)
    SELECT currency, purpose, COALESCE(ledger.amount, 0) AS ledger, COALESCE(days.amount, 0) AS reports
      FROM ledger FULL JOIN days USING (currency, purpose) WHERE COALESCE(ledger.amount, 0) <> COALESCE(days.amount, 0)
    UNION ALL
    SELECT currency, 'all', COALESCE(l.amount, 0), COALESCE(h.amount, 0)
      FROM (SELECT currency, sum(amount)::INT8 AS amount FROM ledger GROUP BY 1) AS l
      FULL JOIN (SELECT currency, sum(net)::INT8 AS amount FROM reports.hours
                  WHERE merchant_id = :merchant_id AND day <= :through GROUP BY 1) AS h USING (currency)
     WHERE COALESCE(l.amount, 0) <> COALESCE(h.amount, 0)
  SQL

  def sales_from(source, db, merchant_id, from:, to:, compare_from: nil, compare_to: nil, currency: nil, item_limit: ITEM_LIMIT,
                 **filters)
    to = [to, source.today].min
    from = [from, to].min
    check_days!(from, to)
    currencies = currencies(db, merchant_id)
    currency ||= currencies.first
    before = compare_from && before(db, source.state, to - from, to, compare_from..(compare_to || compare_from))
    spans = [[from, to], before].compact.map do |first, last, cut_at|
      source.span(from: first, to: last, cut_at:, currency:, **filters)
    end
    found = Sales.new(*spans, item_limit: item_limit.clamp(1, MOST_ITEMS)).call
    found.merge(from:, to:, currency:, currencies:, compare_from: before&.first, compare_to: before&.at(1),
                today: source.today, time_zone: source.state[:time_zone])
  end

  def currencies(db, merchant_id)
    found = db[Ledger::ACCOUNTS].where(owner_type: "merchant", owner_id: merchant_id).distinct.select_order_map(:currency)
    if found.empty?
      ["USD"]
    else
      found.sort_by { it == "USD" ? "" : it }
    end
  end

  # [from, to, cut_at] of the days compared with. A report up to today is only
  # as far as the clock says, so its comparison stops at the same time of day.
  def before(db, state, length, to, days)
    check_days!(days.begin, days.end)
    return [days.begin, days.end] unless to == state[:today]

    last = [days.end, days.begin + length].min
    [days.begin, last, db.get(Sequel.lit("(?::DATE + (now() AT TIME ZONE ?)::TIME) AT TIME ZONE ?",
                                         last, state[:time_zone], state[:time_zone]))]
  end

  def check_days!(from, to)
    raise InvalidRequest, "from must not be after to" if from > to
    raise InvalidRequest, "a report is of at most #{LONGEST} days" if to - from >= LONGEST
  end

  def check_filters!(location_id: nil, channel: nil)
    raise InvalidRequest, "channel must be one of #{CHANNELS.join(', ')}" unless channel.nil? || CHANNELS.include?(channel)
    raise InvalidRequest, "location is not an id" unless location_id.nil? || Jwallet::Shared::Ids.uuid?(location_id)
  end

  def time!(after)
    Time.iso8601(after)
  rescue ArgumentError
    raise InvalidRequest, "after is not a page of these"
  end
  private_class_method :sales_from, :currencies, :before, :check_days!, :check_filters!, :time!
end
