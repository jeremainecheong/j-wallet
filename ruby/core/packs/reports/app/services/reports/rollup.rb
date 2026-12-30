# frozen_string_literal: true

module Reports
  # Works out a shop's finished days, in order, and keeps them. A step takes as
  # many days as hold about CHANGES changes to the shop's balances, and commits
  # its rows together with how far it got, so a day is stored whole or not at
  # all, and never twice.
  #
  # For a shop whose reports are read, the hours of today that are over are kept
  # too. When the day is over they are thrown away and the day is made whole.
  class Rollup
    # Bump when Sums changes what a row means: every shop is worked out again.
    VERSION = 1
    CHANGES = 20_000
    # A payment may commit a little after the time it carries, so a day is
    # finished this long after midnight, and an hour this long after its end.
    SETTLE = "15 minutes"

    KEYS = { hours: %i[day hour currency type method channel location_id] }.freeze
    COLUMNS = {
      hours: KEYS[:hours] + %i[count orders gross fee reward prepaid net],
      accounts: %i[day currency purpose change],
      items: %i[day currency refunded kind product_id name detail tax_name tax_ppm channel location_id quantity amount tax]
    }.freeze

    STATE_SQL = <<~SQL.freeze
      SELECT time_zone, today, closed, hour, built_through,
             IF((today_to AT TIME ZONE time_zone)::DATE = built_through + 1, today_to, NULL) AS today_to
        FROM (SELECT m.time_zone, (now() AT TIME ZONE m.time_zone)::DATE AS today,
                     (((now() - INTERVAL '#{SETTLE}') AT TIME ZONE m.time_zone)::DATE - 1)::DATE AS closed,
                     date_trunc('hour', (now() - INTERVAL '#{SETTLE}') AT TIME ZONE m.time_zone) AT TIME ZONE m.time_zone AS hour,
                     IF(s.time_zone = m.time_zone AND s.version = #{VERSION}, s.built_through, NULL) AS built_through, s.today_to
                FROM onboarding.merchants AS m LEFT JOIN reports.shops AS s ON s.merchant_id = m.id
               WHERE m.id = :merchant_id)
    SQL

    # Where the shop's clock is and how far its days are worked out:
    # {time_zone:, today:, closed:, hour:, built_through:, today_to:}. today_to is
    # a time in the day after built_through, and nil when none of that day is kept.
    def self.state(db, merchant_id) = db.fetch(STATE_SQL, merchant_id:).first

    # The moment a day of the shop's begins.
    def self.starts(db, day, zone) = db.get(Sequel.lit("(?::DATE)::TIMESTAMP AT TIME ZONE ?", day, zone))

    # hours: today's as well. read: because somebody is waiting for them.
    def initialize(db, merchant_id, hours: false, read: false)
      @db = db
      @merchant_id = merchant_id
      @hours = hours || read
      @read = read
    end

    # Goes on until everything is worked out or the seconds are up. True when it
    # is, nil when the next call should go on from there, false when somebody
    # else has the shop.
    def call(seconds:)
      stop_at = clock + seconds
      return true if ready?(Rollup.state(@db, @merchant_id))

      @db[SHOPS].insert_conflict.insert(merchant_id: @merchant_id, time_zone: "UTC", version: 0)
      done = Jwallet::Shared::Db.transaction(@db) { step(mine.skip_locked) }
      # The row we just wrote can look locked for a moment after the commit, so from here on we wait for it.
      done = Jwallet::Shared::Db.transaction(@db) { step(mine) } while done.nil? && clock < stop_at
      done
    end

    private

    def mine = @db[SHOPS].where(merchant_id: @merchant_id).for_update

    # nil means there is more to do, false that somebody else has the shop.
    def step(row)
      row.first or return false
      state = Rollup.state(@db, @merchant_id)
      return true if ready?(state)

      wrote = state[:built_through] && state[:built_through] >= state[:closed] ? add_hours(state) : add_days(state)
      @db[SHOPS].where(merchant_id: @merchant_id).update(wrote.merge(updated_at: Sequel::CURRENT_TIMESTAMP))
      ready?({ **state, **wrote }) || nil
    end

    def add_days(state)
      zone, closed, built = state.values_at(:time_zone, :closed, :built_through)
      first = built ? built + 1 : first_day(zone) || closed
      # Rows made with another clock may be of any day.
      later = built ? { day: (first..) } : {}
      [HOURS, ITEMS, ACCOUNTS].each { @db[it].where(merchant_id: @merchant_id, **later).delete }
      last = first > closed ? closed : last_day(first, closed, zone)
      write(Rollup.starts(@db, first, zone), Rollup.starts(@db, last + 1, zone), zone, COLUMNS.keys) if first <= last
      { time_zone: zone, version: VERSION, built_through: last, today_to: nil }
    end

    # The balances of today are quick to add up, so they are not kept.
    def add_hours(state)
      zone, built, hour = state.values_at(:time_zone, :built_through, :hour)
      write(state[:today_to] || Rollup.starts(@db, built + 1, zone), hour, zone, %i[hours items])
      { today_to: hour, **(@read ? { read_at: Sequel::CURRENT_TIMESTAMP } : {}) }
    end

    # The ledger is read once for all the tables.
    def write(starts, ends, zone, tables)
      inserts = tables.map do |table|
        names = COLUMNS.fetch(table).join(", ")
        "into_#{table} AS (INSERT INTO reports.#{table} (merchant_id, #{names}) " \
          "SELECT :merchant_id::UUID, #{names} FROM (#{Sums::SHARED.fetch(table)}) WHERE true #{again(table)} RETURNING 1)"
      end
      counts = tables.map { "(SELECT count(*) FROM into_#{it})" }
      @db.fetch("WITH #{Sums::EVENTS}, #{inserts.join(', ')} SELECT #{counts.join(' + ')} AS rows",
                merchant_id: @merchant_id, zone:, starts:, ends:).all
    end

    # When the clocks go back, two hours of the day have the same name.
    def again(table)
      keys = KEYS[table] or return
      sums = (COLUMNS.fetch(table) - keys).map { "#{it} = #{table}.#{it} + excluded.#{it}" }
      "ON CONFLICT (merchant_id, #{keys.join(', ')}) DO UPDATE SET #{sums.join(', ')}"
    end

    # The last day of a step that begins with first, itself or later.
    def last_day(first, closed, zone)
      starts = Rollup.starts(@db, first, zone)
      ends = Rollup.starts(@db, closed + 1, zone)
      upto = @db.fetch(Sums::PAGE_ENDS, merchant_id: @merchant_id, starts:, ends:, size: CHANGES).get(:created_at)
      upto ? [first, day_of(upto, zone) - 1].max : closed
    end

    def ready?(state)
      return false unless state[:built_through] && state[:built_through] >= state[:closed]

      !@hours || (!state[:today_to].nil? && state[:today_to] >= state[:hour])
    end

    # One account at a time: asked for all of them in one statement, the
    # database reads every posting they have.
    def first_day(zone)
      accounts = @db[Ledger::ACCOUNTS].where(owner_type: "merchant", owner_id: @merchant_id).select_map(:id)
      first = accounts.filter_map { @db[Ledger::POSTINGS].where(ledger_account_id: it).order(:created_at).get(:created_at) }.min
      first && day_of(first, zone)
    end

    def day_of(time, zone) = @db.get(Sequel.lit("(?::TIMESTAMPTZ AT TIME ZONE ?)::DATE", time, zone))

    def clock = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end
end
