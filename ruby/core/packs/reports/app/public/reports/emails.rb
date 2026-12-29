# frozen_string_literal: true

module Reports
  # A shop's figures by email, for each person on its team who asked: the day
  # before every morning, the week every Monday, the month on its first day.
  #
  # Each period is sent once: the email is queued in the transaction that plans
  # the next, under a key that names the period. After an outage only the
  # latest one goes out. A period without any sales is passed over.
  module Emails
    TABLE = Sequel[:reports][:emails]
    EVERY = %w[DAY WEEK MONTH].freeze
    PERMISSION = "business.view"
    BATCH = 200
    # Yesterday's figures are no use tomorrow.
    USEFUL_HOURS = { "DAY" => 16, "WEEK" => 72, "MONTH" => 240 }.freeze

    # The next seven in the morning a day, week or month starts with at the shop.
    NEXT = <<~SQL
      SELECT (CASE WHEN start + INTERVAL '7 hours' > clock THEN start ELSE start + ('1 ' || lower(unit))::INTERVAL END
              + INTERVAL '7 hours') AT TIME ZONE zone
        FROM (SELECT date_trunc(lower(unit), clock) AS start, clock, unit, zone
                FROM (SELECT now() AT TIME ZONE time_zone AS clock, time_zone AS zone, ?::STRING AS unit
                        FROM onboarding.merchants WHERE id = ?) AS shop) AS period
    SQL

    module_function

    # {every: [...], address:}: what this person gets, and where it goes.
    def find(db, merchant_id:, user_id:)
      reader = reader!(db, merchant_id, user_id)
      { every: EVERY & db[TABLE].where(merchant_id:, user_id:).select_map(:every), address: reader[:email] }
    end

    # every is the whole choice: what is not in it stops.
    def choose(db, merchant_id:, user_id:, every:)
      strange = every - EVERY
      raise InvalidRequest, "every must be #{EVERY.join(', ')}" if strange.any?

      Jwallet::Shared::Db.transaction(db) do
        reader!(db, merchant_id, user_id)
        db[TABLE].where(merchant_id:, user_id:).exclude(every:).delete
        every.uniq.each do |unit|
          db[TABLE].insert_conflict.insert(merchant_id:, user_id:, every: unit, next_at: next_at(db, merchant_id, unit))
        end
      end
      find(db, merchant_id:, user_id:)
    end

    # The shop's clock changed.
    def replan!(db, merchant_id)
      EVERY.each { |unit| db[TABLE].where(merchant_id:, every: unit).update(next_at: next_at(db, merchant_id, unit)) }
    end

    # Queues those that are due. Safe to run twice at once. Returns how many it looked at.
    def run(db, limit: BATCH)
      due = db[TABLE].where { next_at <= Sequel.lit("now()") }.order(:next_at).limit(limit).all
      # One shop's owners ask for the same figures.
      due.group_by { it.values_at(:merchant_id, :every) }.each do |(merchant_id, every), rows|
        digest = Digest.call(db, merchant_id:, every:)
        rows.each { |row| send!(db, row, digest) }
      end
      due.size
    end

    def send!(db, row, digest)
      merchant_id, user_id, every = row.values_at(:merchant_id, :user_id, :every)
      mine = db[TABLE].where(merchant_id:, user_id:, every:)
      Jwallet::Shared::Db.transaction(db) do
        # Someone else sent it, or it was turned off a moment ago.
        next unless mine.where(next_at: row[:next_at]).for_update.first

        reader = Accounts::Members.reader(db, merchant_id:, user_id:, permission: PERMISSION)
        next mine.delete unless reader

        mine.update(next_at: next_at(db, merchant_id, every))
        next unless digest

        Jwallet::Mailer.enqueue(db, template: "sales_report", to: reader[:email], data: digest,
                                    dedupe_key: "sales_report/#{every}/#{digest[:from]}/#{merchant_id}/#{user_id}",
                                    expires_at: Time.now + (USEFUL_HOURS.fetch(every) * 3600))
      end
    end

    def next_at(db, merchant_id, unit) = db.fetch(NEXT, unit, merchant_id).get

    def reader!(db, merchant_id, user_id)
      Accounts::Members.reader(db, merchant_id:, user_id:, permission: PERMISSION) or
        raise InvalidRequest, "this person cannot see the shop's reports"
    end
    private_class_method :send!, :next_at, :reader!
  end
end
