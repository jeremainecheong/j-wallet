# frozen_string_literal: true

module Schedules
  # What an owner can do to a schedule that is already set up. The caller
  # holds the row's lock.
  class Change
    OVER = { status: "ENDED", next_on: nil, next_at: nil, retry_at: nil }.freeze

    def initialize(db, schedule)
      @db = db
      @schedule = schedule
    end

    def call(change, skip_on: nil)
      case change
      when "STOP" then save(**OVER)
      when "PAUSE" then save(status: "PAUSED", retry_at: nil)
      when "RESUME" then resume
      when "SKIP" then skip(skip_on)
      end
    end

    # Goes on to the first date after this day, or ends when there is none.
    def move_on(after:, **changes)
      next_on = Calendar.after(@schedule, after)
      return save(**changes, **OVER) if next_on.nil?

      save(**changes, next_on:, next_at: Calendar.morning(@db, next_on, @schedule[:time_zone]), retry_at: nil)
    end

    private

    # What was missed while paused is not made up for.
    def resume
      return if @schedule[:status] == "ACTIVE"

      today = Calendar.today(@db, @schedule[:time_zone])
      raise InvalidRequest, "Its date has passed. Plan a new payment" if Calendar.after(@schedule, today).nil?

      move_on(after: today, status: "ACTIVE", misses: 0, missed_why: nil)
    end

    # Names the date, so that asking twice does not skip two.
    def skip(date)
      raise InvalidRequest, "Resume it first" unless @schedule[:status] == "ACTIVE"
      return unless @schedule[:next_on].iso8601 == date.to_s
      raise InvalidRequest, "This happens once. Stop it instead" if Calendar.after(@schedule, @schedule[:next_on]).nil?

      @db[RUNS].insert_conflict.insert(schedule_id: @schedule[:id], due_on: @schedule[:next_on], status: "SKIPPED",
                                       amount: @schedule[:amount])
      move_on(after: @schedule[:next_on])
    end

    def save(**) = Schedules.save(@db, @schedule, **)
  end
end
