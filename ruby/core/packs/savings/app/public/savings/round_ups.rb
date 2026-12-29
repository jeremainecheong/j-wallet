# frozen_string_literal: true

module Savings
  # Round-ups: the change of every purchase paid from the balance, up to the
  # next whole dollar, set aside in one pot.
  #
  # Paying does no extra work and never waits for a pot. The change is added
  # up from the payments themselves, and moves once a day as one deposit, so a
  # week of coffees is seven lines in the wallet's history and not thirty.
  # When the balance has less than the change, what there is moves and the
  # rest is let go: saving must never be the reason a payment fails.
  module RoundUps
    TABLE = Sequel[:wallet][:round_ups]
    MULTIPLES = [1, 2, 5].freeze
    EVERY = "20 hours"
    # A payment is dated when its transaction starts and seen when it ends.
    # Leaving out the last seconds means none is dated before counted_to and
    # only seen after.
    SETTLED = "10 seconds"
    UP_TO = Sequel.lit("now() - ?::INTERVAL", SETTLED)

    WAITING_SQL = <<~SQL
      SELECT count(*) AS purchases, COALESCE(sum(change), 0)::INT8 AS change
        FROM (SELECT mod(100 - mod(amount - reward_amount, 100), 100) AS change
                FROM payments.payments@payments_by_wallet
               WHERE wallet_id = :wallet_id AND created_at > :since AND created_at <= now() - :settled::INTERVAL)
       WHERE change > 0
    SQL

    module_function

    # {pot_id:, multiple:, waiting:, purchases:}, or nil when round-ups are off.
    def find(db, wallet)
      rule = db[TABLE].where(wallet_id: wallet[:id], status: "ON").first or return
      rule.slice(:pot_id, :multiple).merge(waiting(db, rule))
    end

    # Turns round-ups on, or changes them. Purchases count from now on.
    def set(db, wallet_id:, pot_id:, multiple:)
      raise InvalidRequest, "Round-ups can be 1, 2 or 5 times the change" unless MULTIPLES.include?(multiple)

      Jwallet::Shared::Db.transaction(db) do
        Savings.open!(Savings.row!(db, wallet_id:, pot_id:))
        on = { pot_id:, multiple:, status: "ON", updated_at: Sequel::CURRENT_TIMESTAMP }
        # Change already waiting keeps waiting; time spent switched off does not count.
        counted_to = Sequel.case([[{ Sequel[:round_ups][:status] => "OFF" }, Sequel::CURRENT_TIMESTAMP]],
                                 Sequel[:round_ups][:counted_to])
        db[TABLE].insert_conflict(target: :wallet_id, update: { **on, counted_to: }).insert(wallet_id:, **on)
      end
    end

    def turn_off(db, wallet_id:) = off(db, wallet_id:)
    def stop_for_pot(db, pot_id) = off(db, pot_id:)

    # Moves what is waiting now. Nothing to move is not an error.
    def move_now(db, actor:, key:, wallet_id:)
      Idempotency.settle(db, actor:, operation: "savings.round_ups", key:, params: { wallet_id: }, refusals: REFUSALS) do
        { "moved_minor" => settle(db, wallet_id) }
      end
    end

    # Every wallet whose day is up, each in its own transaction. Returns
    # [wallets looked at, wallets that moved money].
    def run_due(db, limit: 200)
      due = db[TABLE].join(Wallet::WALLETS, id: :wallet_id).where(Sequel[:round_ups][:status] => "ON")
                     .where(Sequel[:wallets][:status] => "ACTIVE")
                     .where(Sequel[:counted_to] < Sequel.lit("now() - ?::INTERVAL", EVERY))
                     .order(:counted_to).limit(limit).select_map(:wallet_id)
      moved = due.count { |wallet_id| Jwallet::Shared::Db.transaction(db) { settle(db, wallet_id) }.positive? }
      [due.size, moved]
    end

    def waiting(db, rule)
      row = db.fetch(WAITING_SQL, wallet_id: rule[:wallet_id], since: rule[:counted_to], settled: SETTLED).first
      { waiting: row[:change] * rule[:multiple], purchases: row[:purchases] }
    end

    # Moves one wallet's change; returns how much, in minor units.
    def settle(db, wallet_id)
      wallet = Wallet.find!(db, wallet_id)
      Wallet.lock_for_movement!(db, [wallet_id], wallet[:currency])
      rule = db[TABLE].where(wallet_id:, status: "ON").for_update.first or return 0
      waiting, purchases = waiting(db, rule).values_at(:waiting, :purchases)
      minor = waiting.zero? ? 0 : [waiting, Wallet::Limits.free(db, wallet)].min
      if minor.positive?
        amount = Jwallet::Shared::Money.new(amount_minor: minor, currency: wallet[:currency])
        Move.new(db).into(wallet_id:, pot_id: rule[:pot_id], amount:, kind: "ROUND_UP", purchases:)
      end
      db[TABLE].where(wallet_id:).update(counted_to: Sequel.function(:greatest, :counted_to, UP_TO))
      minor
    end

    def off(db, **which)
      db[TABLE].where(status: "ON", **which).update(status: "OFF", updated_at: Sequel::CURRENT_TIMESTAMP)
    end
    private_class_method :waiting, :settle, :off
  end
end
