# frozen_string_literal: true

require "date"
require "tzinfo"

module Store
  # When a store is open and which pickup times it can offer. Times go in and
  # out as moments; only the arithmetic happens on the shop's own clock.
  # Pickup times are on a grid that starts at midnight, one slot apart.
  class Calendar
    DAYS = %w[mon tue wed thu fri sat sun].freeze

    Day = Data.define(:date, :slots)

    # busy is the pickup times already promised, for a store with a limit per slot.
    def initialize(store, now: Time.now, busy: [])
      @store = store
      @now = now
      @zone = TZInfo::Timezone.get(store[:time_zone])
      @slot = store[:slot_minutes] * 60
      @prep = store[:prep_minutes] * 60
      @load = busy.map { slot_of(it) }.tally
    end

    # When it closes, if it is open now.
    def closes_at = ranges(today).find { |opens, closes| opens <= @now && @now < closes }&.last

    # The same, but a store whose next day begins where this one ends does not close at midnight.
    def open_until
      closes = closes_at or return
      tomorrow = ranges(today + 1).find { |opens, _| opens == closes }
      tomorrow ? tomorrow.last : closes
    end

    # The next time it opens within a week, or nil.
    def opens_at
      (0..7).each do |ahead|
        opens = ranges(today + ahead).map(&:first).find { it > @now }
        return opens if opens
      end
      nil
    end

    # When an order placed now could be ready, or nil when the shop is closed
    # or has too little time left today.
    def soonest
      closes = open_until or return
      ready = @now + @prep
      ready = Time.at(slot_of(ready) + @slot) until ready > closes || room?(ready)
      ready unless ready > closes
    end

    # The days somebody can choose, each with its free times. A day without any is left out.
    def days
      (0..@store[:days_ahead]).filter_map do |ahead|
        date = today + ahead
        slots = ranges(date).flat_map { |opens, closes| times_between(opens, closes) }
        Day.new(date:, slots:) if slots.any?
      end
    end

    # Whether this is one of the times on offer.
    def offers?(time) = days.any? { it.slots.include?(time) }

    private

    def today = @zone.utc_to_local(@now.getutc).to_date

    def times_between(opens, closes)
      first = [opens, @now].max + @prep
      start = slot_of(first)
      start += @slot if start < first.to_i
      start.step(closes.to_i, @slot).map { Time.at(it) }.select { room?(it) }
    end

    def room?(time) = @store[:slot_limit].nil? || @load.fetch(slot_of(time), 0) < @store[:slot_limit]

    # The start of the slot this moment falls in, in epoch seconds, by the shop's clock.
    def slot_of(time)
      seconds = time.to_i
      offset = @zone.period_for_utc(Time.at(seconds).getutc).observed_utc_offset
      ((seconds + offset) / @slot * @slot) - offset
    end

    def ranges(date)
      return [] if @store[:closed_dates].include?(date.iso8601)

      @store[:hours].fetch(DAYS[date.cwday - 1], []).map { |range| range.map { moment(date, it) } }
    end

    # Minutes after midnight on the wall clock. A time the clocks skip counts
    # as an hour later, one they repeat as the first of the two.
    def moment(date, minutes)
      local = Time.utc(date.year, date.month, date.day) + (minutes * 60)
      begin
        @zone.local_to_utc(local, true)
      rescue TZInfo::PeriodNotFound
        @zone.local_to_utc(local + 3600, true)
      end.then { Time.at(it.to_i) }
    end
  end
end
