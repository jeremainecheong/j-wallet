# frozen_string_literal: true

module Reports
  # Works out a shop's finished days, in order, and keeps them. A step takes up
  # to a month and commits its rows together with how far it got, so a day is
  # stored whole or not at all, and never twice.
  class Rollup
    # Bump when Sums changes what a row means: every shop is worked out again.
    VERSION = 1
    DAYS = 31
    # A payment may commit a little after the time it carries, so a day is
    # finished this long after midnight.
    SETTLE = "15 minutes"

    COLUMNS = {
      hours: %i[day hour currency type method channel location_id count orders gross fee reward prepaid net],
      accounts: %i[day currency purpose change],
      items: %i[day currency refunded kind product_id name detail tax_name tax_ppm channel location_id quantity amount tax]
    }.freeze
    SOURCES = [[:hours, Sums::HOURS], [:accounts, Sums::ACCOUNTS], [:items, Sums::ITEMS]].freeze

    STATE_SQL = <<~SQL.freeze
      SELECT m.time_zone, (now() AT TIME ZONE m.time_zone)::DATE AS today,
             (((now() - INTERVAL '#{SETTLE}') AT TIME ZONE m.time_zone)::DATE - 1)::DATE AS closed,
             IF(s.time_zone = m.time_zone AND s.version = #{VERSION}, s.built_through, NULL) AS built_through
        FROM onboarding.merchants AS m LEFT JOIN reports.shops AS s ON s.merchant_id = m.id
       WHERE m.id = :merchant_id
    SQL

    # Where the shop's clock is and how far its days are worked out:
    # {time_zone:, today:, closed:, built_through:}.
    def self.state(db, merchant_id) = db.fetch(STATE_SQL, merchant_id:).first

    # The moment a day of the shop's begins.
    def self.starts(db, day, zone) = db.get(Sequel.lit("(?::DATE)::TIMESTAMP AT TIME ZONE ?", day, zone))

    def initialize(db, merchant_id)
      @db = db
      @merchant_id = merchant_id
    end

    # Goes on until everything is worked out or the seconds are up. True when
    # it is; the next call goes on from there.
    def call(seconds:)
      stop_at = clock + seconds
      return true if ready?(Rollup.state(@db, @merchant_id))

      @db[SHOPS].insert_conflict.insert(merchant_id: @merchant_id, time_zone: "UTC", version: 0)
      loop do
        done = Jwallet::Shared::Db.transaction(@db) { step }
        return done unless done.nil?
        return false if clock > stop_at
      end
    end

    private

    # nil means there is more to do. Whoever finds the shop taken leaves it to them.
    def step
      return false unless @db[SHOPS].where(merchant_id: @merchant_id).for_update.skip_locked.first

      state = Rollup.state(@db, @merchant_id)
      return true if ready?(state)

      zone, closed, built = state.values_at(:time_zone, :closed, :built_through)
      first = built ? built + 1 : first_day(zone) || closed
      last = [first + DAYS - 1, closed].min
      write(built && first, first, last, zone) if first <= last
      @db[SHOPS].where(merchant_id: @merchant_id)
                .update(time_zone: zone, version: VERSION, built_through: [last, closed].min, updated_at: Sequel::CURRENT_TIMESTAMP)
      last >= closed || nil
    end

    # clear_from nil: rows made with another clock may be of any day before.
    def write(clear_from, first, last, zone)
      starts = Rollup.starts(@db, first, zone)
      ends = Rollup.starts(@db, last + 1, zone)
      [HOURS, ITEMS, ACCOUNTS].each { @db[it].where(merchant_id: @merchant_id, day: (clear_from..last)).delete }
      SOURCES.each do |table, sql|
        names = COLUMNS.fetch(table).join(", ")
        insert = "INSERT INTO reports.#{table} (merchant_id, #{names}) SELECT :merchant_id::UUID, #{names} FROM (#{sql})"
        @db[insert, { merchant_id: @merchant_id, zone:, starts:, ends: }].insert
      end
    end

    def ready?(state) = state[:built_through] && state[:built_through] >= state[:closed]

    # One account at a time: asked for all of them in one statement, the
    # database reads every posting they have.
    def first_day(zone)
      accounts = @db[Ledger::ACCOUNTS].where(owner_type: "merchant", owner_id: @merchant_id).select_map(:id)
      first = accounts.filter_map { @db[Ledger::POSTINGS].where(ledger_account_id: it).order(:created_at).get(:created_at) }.min
      first && @db.get(Sequel.lit("(?::TIMESTAMPTZ AT TIME ZONE ?)::DATE", first, zone))
    end

    def clock = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end
end
