# frozen_string_literal: true

module Reports
  # Works out a shop's finished days, in order, and keeps them. A step takes as
  # many days as hold about CHANGES changes to the shop's balances, and commits
  # its rows together with how far it got, so a day is stored whole or not at
  # all, and never twice.
  #
  # The ledger is read before that transaction, a moment in the past (AS OF
  # SYSTEM TIME): it no longer changes for hours that are over. A transaction
  # that has read tens of thousands of rows is started over for what others
  # write near any of them, and a big shop's never got through. So the shop is
  # taken for a while instead of locked, and whoever has it is the only one to write.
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
    # Longer than any step. A process that dies in the middle keeps the shop from the others for this long.
    TAKEN = Sequel.lit("now() + INTERVAL '2 minutes'")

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
      return false unless take

      begin
        done = step
        done = step while done.nil? && clock < stop_at
        done
      ensure
        mine.update(taken_by: nil, taken_until: nil)
      end
    end

    private

    def take
      @taken_by = SecureRandom.uuid
      free = @db[SHOPS].where(merchant_id: @merchant_id).where { (taken_until =~ nil) | (taken_until < Sequel::CURRENT_TIMESTAMP) }
      Jwallet::Shared::Db.retrying(@db) { free.update(taken_by: @taken_by, taken_until: TAKEN) } == 1
    end

    def mine = @db[SHOPS].where(merchant_id: @merchant_id, taken_by: @taken_by)

    # nil means there is more to do, false that it took too long and somebody else has the shop.
    def step
      state = Rollup.state(@db, @merchant_id)
      return true if ready?(state)

      hours = state[:built_through] && state[:built_through] >= state[:closed]
      old, rows, wrote = hours ? add_hours(state) : add_days(state)
      Jwallet::Shared::Db.transaction(@db) do
        next false unless mine.for_update.first

        [HOURS, ITEMS, ACCOUNTS].each { @db[it].where(merchant_id: @merchant_id, **old).delete } if old
        rows.each { |table, made| keep(table, made) if made }
        mine.update(wrote.merge(updated_at: Sequel::CURRENT_TIMESTAMP, taken_until: TAKEN))
        ready?({ **state, **wrote }) || nil
      end
    end

    # These two return [which of its rows go, the new ones, how far it got].
    def add_days(state)
      zone, closed, built = state.values_at(:time_zone, :closed, :built_through)
      first = built ? built + 1 : first_day(zone) || closed
      last = first > closed ? closed : last_day(first, closed, zone)
      rows = first > last ? {} : made(Rollup.starts(@db, first, zone), Rollup.starts(@db, last + 1, zone), zone, COLUMNS.keys)
      # Rows made with another clock may be of any day.
      [built ? { day: (first..) } : {}, rows, { time_zone: zone, version: VERSION, built_through: last, today_to: nil }]
    end

    # The balances of today are quick to add up, so they are not kept.
    def add_hours(state)
      zone, built, hour = state.values_at(:time_zone, :built_through, :hour)
      rows = made(state[:today_to] || Rollup.starts(@db, built + 1, zone), hour, zone, %i[hours items])
      [nil, rows, { today_to: hour, **(@read ? { read_at: Sequel::CURRENT_TIMESTAMP } : {}) }]
    end

    # {table => its rows as JSON}. The ledger is read once for all the tables.
    def made(starts, ends, zone, tables)
      made = tables.map { "#{it} AS (#{Sums::SHARED.fetch(it)})" }
      rows = tables.map { "(SELECT jsonb_agg(#{it}) FROM #{it})::STRING AS #{it}" }
      @db.fetch("WITH #{Sums::EVENTS}, #{made.join(', ')} SELECT #{rows.join(', ')} FROM (VALUES (1)) AS once " \
                "AS OF SYSTEM TIME '-5ms'", merchant_id: @merchant_id, zone:, starts:, ends:).first
    end

    def keep(table, rows)
      names = COLUMNS.fetch(table).join(", ")
      @db[<<~SQL, merchant_id: @merchant_id, rows:].insert
        INSERT INTO reports.#{table} (merchant_id, #{names}) SELECT :merchant_id::UUID, #{names}
          FROM jsonb_populate_recordset(NULL::reports.#{table}, :rows::JSONB) WHERE true #{again(table)}
      SQL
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
