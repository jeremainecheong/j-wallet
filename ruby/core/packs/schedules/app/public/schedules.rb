# frozen_string_literal: true

require "date"
require "securerandom"

# Planned payments: money that leaves a wallet on a date its owner chose, once
# or again and again, for another person or for one of the owner's own pots.
#
# A date that comes round makes the same transfer or deposit the owner could
# make by hand, under the same limits. Being due gives no right to money: a
# wallet that is short misses the date and is told.
module Schedules
  TABLE = Sequel[:wallet][:schedules]
  RUNS = Sequel[:wallet][:schedule_runs]
  OPEN = %w[ACTIVE PAUSED].freeze
  EVERY = %w[ONCE WEEK FORTNIGHT MONTH].freeze
  CHANGES = %w[PAUSE RESUME SKIP STOP].freeze
  MAX_OPEN = 50
  MAX_NOTE = 80
  MAX_AMOUNT_MINOR = 1_000_000_00
  MAX_YEARS = 5

  class NotFound < StandardError; end
  class InvalidRequest < StandardError; end
  class TooMany < StandardError; end

  LIST_SQL = <<~SQL
    SELECT s.*, w.owner_id AS to_owner_id, a.email AS to_email, p.name AS pot_name
      FROM wallet.schedules s
      LEFT JOIN wallet.wallets w ON w.id = s.to_wallet_id
      LEFT JOIN identity.buyer_accounts a ON a.buyer_id = w.owner_id
      LEFT JOIN wallet.pots p ON p.id = s.pot_id
  SQL

  module_function

  # Schedules that are not over, soonest first, paused ones last.
  def list(db, wallet_id:)
    wallet = Wallet.find!(db, wallet_id)
    db.fetch("#{LIST_SQL} WHERE s.wallet_id = ? AND s.status IN ('ACTIVE', 'PAUSED') " \
             "ORDER BY s.status, s.next_on, s.created_at", wallet[:id]).all
  end

  def find!(db, wallet_id:, schedule_id:)
    raise NotFound, "schedule not found" unless [wallet_id, schedule_id].all? { Jwallet::Shared::Ids.uuid?(it) }

    db.fetch("#{LIST_SQL} WHERE s.id = ? AND s.wallet_id = ?", schedule_id, wallet_id).first or
      raise NotFound, "schedule not found"
  end

  # Plans a payment once per idempotency key; returns the schedule's id.
  # Exactly one of to_wallet_id and pot_id says where the money goes.
  def create(db, actor:, key:, wallet_id:, amount:, every:, first_on:, time_zone:, to_wallet_id: nil, pot_id: nil,
             note: "", until_on: nil)
    terms = { **money(amount.amount_minor, note), currency: amount.currency, time_zone:,
                                                  **Calendar.terms(every:, first_on:, until_on:) }
    next_at = Calendar.morning(db, terms[:first_on], time_zone)
    params = { wallet_id:, to_wallet_id:, pot_id:, **terms.transform_values { it.is_a?(Date) ? it.iso8601 : it } }
    Idempotency.settle(db, actor:, operation: "schedules.create", key:, params:, refusals: { TooMany => %i[message] }) do
      wallet, = Wallet.lock_for_movement!(db, [wallet_id, to_wallet_id].compact.uniq, amount.currency)
      destination!(db, wallet, to_wallet_id:, pot_id:)
      if db[TABLE].where(wallet_id:, status: OPEN).count >= MAX_OPEN
        raise TooMany, "You can have up to #{MAX_OPEN} planned payments. Stop one you no longer need"
      end

      id = SecureRandom.uuid
      db[TABLE].insert(id:, wallet_id:, to_wallet_id:, pot_id:, **terms, next_on: terms[:first_on], next_at:)
      { "schedule_id" => id }
    end.fetch("schedule_id")
  end

  # A new amount or note, from the next date on.
  def update(db, wallet_id:, schedule_id:, amount_minor:, note:)
    terms = money(amount_minor, note)
    Jwallet::Shared::Db.transaction(db) do
      schedule = open!(db, wallet_id:, schedule_id:)
      save(db, schedule, **terms)
    end
  end

  # PAUSE, RESUME, SKIP or STOP. Repeating one changes nothing more.
  def change(db, wallet_id:, schedule_id:, change:, skip_on: nil)
    raise InvalidRequest, "Unknown change" unless CHANGES.include?(change)

    Jwallet::Shared::Db.transaction(db) do
      schedule = row!(db, wallet_id:, schedule_id:)
      next if schedule[:status] == "ENDED" && change == "STOP"

      raise InvalidRequest, "This planned payment is over" if schedule[:status] == "ENDED"

      Change.new(db, schedule).call(change, skip_on:)
    end
  end

  # A closed pot takes no more deposits.
  def stop_for_pot(db, pot_id:)
    db[TABLE].where(pot_id:, status: OPEN).update(**Change::OVER, updated_at: Sequel::CURRENT_TIMESTAMP)
  end

  # Moves what is due. Returns [looked at, moved].
  def run_due(db, limit: 200)
    due = db[TABLE].where(status: "ACTIVE").where { next_at <= Sequel::CURRENT_TIMESTAMP }
                   .where(Sequel.lit("retry_at IS NULL OR retry_at <= now()")).order(:next_at).limit(limit).select_map(:id)
    run = Run.new(db)
    [due.size, due.count { |id| run.call(id) == :done }]
  end

  # Looks a day ahead, once for each date. Returns [looked at, owners told].
  def warn_short(db, limit: 200)
    soon = db[TABLE].where(status: "ACTIVE")
                    .where(Sequel.lit("next_at > now() AND next_at <= now() + INTERVAL '1 day'"))
                    .where(Sequel.lit("warned_for IS DISTINCT FROM next_on")).order(:next_at).limit(limit).select_map(:id)
    [soon.size, soon.count { |id| Warn.new(db).call(id) }]
  end

  def row!(db, wallet_id:, schedule_id:)
    raise NotFound, "schedule not found" unless [wallet_id, schedule_id].all? { Jwallet::Shared::Ids.uuid?(it) }

    db[TABLE].where(id: schedule_id, wallet_id:).for_update.first or raise NotFound, "schedule not found"
  end

  def open!(db, **)
    schedule = row!(db, **)
    raise InvalidRequest, "This planned payment is over" if schedule[:status] == "ENDED"

    schedule
  end

  def save(db, schedule, **changes)
    db[TABLE].where(id: schedule[:id]).update(**changes, updated_at: Sequel::CURRENT_TIMESTAMP)
  end

  def money(minor, note)
    raise InvalidRequest, "Enter an amount more than zero" unless minor.positive?
    raise InvalidRequest, "A planned payment can be up to $1,000,000" if minor > MAX_AMOUNT_MINOR

    note = note.to_s.strip.gsub(/\s+/, " ")
    raise InvalidRequest, "Keep the note to #{MAX_NOTE} characters" if note.length > MAX_NOTE

    { amount: minor, note: }
  end

  def destination!(db, wallet, to_wallet_id:, pot_id:)
    raise InvalidRequest, "Choose a person or a pot" unless [to_wallet_id, pot_id].compact.one?
    raise InvalidRequest, "You cannot send money to yourself" if to_wallet_id == wallet[:id]

    Savings.open!(Savings.row!(db, wallet_id: wallet[:id], pot_id:)) if pot_id
  rescue Savings::NotFound, Savings::Closed
    raise InvalidRequest, "That pot is closed"
  end
  private_class_method :money, :destination!
end
