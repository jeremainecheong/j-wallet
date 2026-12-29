# frozen_string_literal: true

module Schedules
  # One date of one schedule. The money and the row that says it moved are one
  # transaction, so a date pays once however often this runs.
  #
  # When the money cannot move, that is tried again every hour for a day: pay
  # may land at noon. Then the date is missed, never paid late, and three
  # missed in a row pause the schedule.
  class Run
    RETRY_EVERY = Sequel.lit("now() + INTERVAL '1 hour'")
    GIVE_UP_AFTER = 24 * 60 * 60
    MISSES_TO_PAUSE = 3
    # Why a date can be missed, in words for the owner. Limits say it themselves.
    SHORT = "There was not enough in your balance"
    UNAVAILABLE = "The money could not be sent"
    CHECKING = "We are checking this payment to keep your money safe"

    def initialize(db)
      @db = db
    end

    # :done, :retrying, :missed, :ended, or nil when it is not due after all.
    def call(id)
      attempt(id)
    rescue Ledger::InsufficientFunds
      failed(id, SHORT)
    rescue Identity::LimitExceeded => e
      failed(id, e.message)
    rescue Risk::Refused => e
      # Once staff approve it, a later try goes through.
      failed(id, e.code == "stopped_for_safety" ? UNAVAILABLE : CHECKING)
    rescue Wallet::InvalidRequest, Wallet::NotFound
      failed(id, UNAVAILABLE)
    rescue Savings::Closed
      with(id) { |schedule| Change.new(@db, schedule).call("STOP") && :ended }
    end

    private

    def attempt(id)
      risk = check(id)
      with(id) do |schedule|
        amount = money(schedule)
        transfer_id = schedule[:pot_id] ? put_aside(schedule, amount) : send_money(schedule, amount, risk)
        record(schedule, status: "DONE", transfer_id:)
        move_on(schedule, misses: 0, missed_why: nil)
        risk.record(transfer_id)
        :done
      end
    end

    # Money to a person is checked for fraud like any transfer, each time: an
    # account can be taken over after its owner made the plan.
    def check(id)
      schedule = @db[TABLE].where(id:, pot_id: nil).first or return Risk::Unchecked
      Risk.check(operation: "transfer", actor: "schedules", key: "#{id}:#{schedule[:next_on]}", amount: money(schedule),
                 from_wallet_id: schedule[:wallet_id], to_wallet_id: schedule[:to_wallet_id])
    end

    def money(schedule) = Jwallet::Shared::Money.new(amount_minor: schedule[:amount], currency: schedule[:currency])

    def send_money(schedule, amount, risk)
      Wallet.transfer_within(@db, from_wallet_id: schedule[:wallet_id], to_wallet_id: schedule[:to_wallet_id],
                                  amount:) { risk.enforce!(@db) }.fetch("transfer_id")
    end

    def put_aside(schedule, amount)
      Savings.put_in_within(@db, wallet_id: schedule[:wallet_id], pot_id: schedule[:pot_id], amount:, kind: "SCHEDULED")
      nil
    end

    def failed(id, why)
      with(id) do |schedule, now|
        if now < schedule[:next_at] + GIVE_UP_AFTER
          Schedules.save(@db, schedule, retry_at: RETRY_EVERY, missed_why: why)
          next :retrying
        end

        misses = schedule[:misses] + 1
        paused = misses >= MISSES_TO_PAUSE && schedule[:every] != "ONCE"
        record(schedule, status: "MISSED", why:)
        move_on(schedule, misses:, missed_why: why, **(paused ? { status: "PAUSED" } : {}))
        tell(schedule, why:, paused:)
        :missed
      end
    end

    # The locked schedule and the time, if it is still due.
    def with(id)
      Jwallet::Shared::Db.transaction(@db) do
        schedule = @db[TABLE].where(id:, status: "ACTIVE").where { next_at <= Sequel::CURRENT_TIMESTAMP }.for_update.first
        schedule && yield(schedule, @db.get(Sequel::CURRENT_TIMESTAMP))
      end
    end

    # Dates that passed while nothing ran are let go, not paid all at once.
    def move_on(schedule, **)
      after = [schedule[:next_on], Calendar.today(@db, schedule[:time_zone])].max
      Change.new(@db, schedule).move_on(after:, **)
    end

    def record(schedule, **)
      @db[RUNS].insert(schedule_id: schedule[:id], due_on: schedule[:next_on], **schedule.slice(:amount, :note), **)
    end

    def tell(schedule, **)
      Jwallet::Shared::Outbox.append(@db, topic: Wallet::EVENTS_TOPIC, partition_key: schedule[:wallet_id],
                                          event_type: "wallet.schedule.missed",
                                          payload: { schedule_id: schedule[:id], wallet_id: schedule[:wallet_id],
                                                     due_on: schedule[:next_on].iso8601, amount_minor: schedule[:amount],
                                                     currency: schedule[:currency], ** })
    end
  end
end
