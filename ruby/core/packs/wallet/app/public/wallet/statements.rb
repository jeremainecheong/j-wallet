# frozen_string_literal: true

module Wallet
  # The wallet month by month: what it held at the start and the end of each,
  # and what went in and out between. The movements themselves are
  # Wallet.activity between the same two moments, so a statement always adds up.
  #
  # Balances are worked back from the one the wallet has now, in one
  # transaction, so a payment made meanwhile cannot fall between the two reads.
  module Statements
    MAX_MONTHS = 24
    TIME_ZONE = %r{\A[A-Za-z0-9_+\-/]{1,64}\z}

    # starts_at and ends_at are Times; saved is what pots held at the end.
    Month = Data.define(:month, :currency, :starts_at, :ends_at, :opening, :closing, :money_in, :money_out, :saved)

    ACCOUNTS = <<~SQL
      SELECT ledger_account_id AS id, false AS pot FROM wallet.wallets WHERE id = :wallet_id
      UNION ALL
      SELECT ledger_account_id, true FROM wallet.pots WHERE wallet_id = :wallet_id
    SQL

    HELD = <<~SQL.freeze
      SELECT a.pot, sum(b.amount)::INT8 AS amount
        FROM (#{ACCOUNTS}) AS a INNER LOOKUP JOIN ledger.balances AS b ON b.ledger_account_id = a.id GROUP BY 1
    SQL

    MOVED = <<~SQL.freeze
      SELECT a.pot, to_char(p.created_at AT TIME ZONE :time_zone, 'YYYY-MM') AS month,
             sum(greatest(p.amount, 0))::INT8 AS money_in, sum(least(p.amount, 0))::INT8 AS money_out
        FROM (#{ACCOUNTS}) AS a INNER LOOKUP JOIN ledger.postings AS p ON p.ledger_account_id = a.id
       WHERE p.created_at >= :since GROUP BY 1, 2
    SQL

    module_function

    # The months since the wallet opened, newest first, as Month.
    def list(db, wallet_id:, time_zone:, months: 12)
      raise InvalidRequest, "months must be between 1 and #{MAX_MONTHS}" unless months.between?(1, MAX_MONTHS)
      raise InvalidRequest, "time_zone is not one we know" unless TIME_ZONE.match?(time_zone.to_s)

      Jwallet::Shared::Db.transaction(db) do
        wallet = Wallet.find!(db, wallet_id)
        starts = starts(db, wallet, time_zone, months)
        moved = db.fetch(MOVED, wallet_id:, time_zone:, since: starts.last[:starts_at]).as_hash(%i[pot month])
        held = db.fetch(HELD, wallet_id:).as_hash(:pot, :amount)
        work_back(starts, moved, held).map { Month.new(**it, currency: wallet[:currency]) }
      end
    end

    # The first moment of each month and of the one after it, newest first.
    def starts(db, wallet, time_zone, months)
      db.fetch(<<~SQL, time_zone:, back: months - 1, opened: wallet[:created_at]).all
        SELECT to_char(m, 'YYYY-MM') AS month, m AT TIME ZONE :time_zone AS starts_at,
               (m + INTERVAL '1 month') AT TIME ZONE :time_zone AS ends_at
          FROM (SELECT date_trunc('month', now() AT TIME ZONE :time_zone) - n * INTERVAL '1 month' AS m
                  FROM generate_series(0, :back) AS n) AS t
         WHERE (m + INTERVAL '1 month') AT TIME ZONE :time_zone > :opened
         ORDER BY m DESC
      SQL
    rescue Sequel::DatabaseError => e
      raise InvalidRequest, "time_zone is not one we know" if e.message.include?("time zone")

      raise
    end

    def work_back(starts, moved, held)
      closing = held.fetch(false, 0)
      saved = held.fetch(true, 0)
      starts.map do |start|
        here = moved.fetch([false, start[:month]], { money_in: 0, money_out: 0 })
        pots = moved.fetch([true, start[:month]], { money_in: 0, money_out: 0 })
        opening = closing - here[:money_in] - here[:money_out]
        month = start.merge(opening:, closing:, money_in: here[:money_in], money_out: -here[:money_out], saved:)
        closing = opening
        saved -= pots[:money_in] + pots[:money_out]
        month
      end
    end
  end
end
