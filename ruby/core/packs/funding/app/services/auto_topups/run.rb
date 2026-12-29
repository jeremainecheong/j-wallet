# frozen_string_literal: true

module AutoTopups
  # One pass over the rules whose wallet has run low. Each rule is taken in
  # its own transaction with its row locked and looked at again, so passes
  # that overlap start one top-up between them.
  class Run
    # Balance plus what is still to come from top-ups on their way: a wallet
    # already waiting for $50 does not need another $50.
    DUE_SQL = <<~SQL
      SELECT r.wallet_id
        FROM wallet.auto_topups AS r
        JOIN wallet.wallets AS w ON w.id = r.wallet_id AND w.status = 'ACTIVE'
        JOIN ledger.balances AS b ON b.ledger_account_id = w.ledger_account_id
       WHERE r.status = 'ON' AND (r.last_run_at IS NULL OR r.last_run_at < now() - :rest::INTERVAL)
         AND b.amount < r.threshold
         AND b.amount + (SELECT COALESCE(sum(t.amount - t.advanced), 0) FROM wallet.topups AS t
                          WHERE t.wallet_id = r.wallet_id AND t.status = 'PENDING') < r.threshold
    SQL

    def initialize(db)
      @db = db
    end

    def call(limit:)
      due = @db.fetch("#{DUE_SQL} ORDER BY r.last_run_at NULLS FIRST LIMIT :limit", rest: REST, limit:).map(:wallet_id)
      due.filter_map { |wallet_id| Jwallet::Shared::Db.transaction(@db) { run(wallet_id) } }
    end

    private

    # Returns the payment attempt to run, or nil when nothing was started.
    def run(wallet_id)
      rule = @db[TABLE].where(wallet_id:).for_update.first
      return if @db.fetch("#{DUE_SQL} AND r.wallet_id = :wallet_id", rest: REST, wallet_id:).empty?
      return skip(rule, "monthly_limit") if spent(wallet_id) + rule[:amount] > rule[:monthly_cap]

      amount = Jwallet::Shared::Money.new(amount_minor: rule[:amount], currency: rule[:currency])
      started = rule[:card_id] ? by_card(rule, amount) : from_bank(rule, amount)
      ran(wallet_id, skipped_reason: nil)
      started.fetch("payment_attempt")
    rescue SavedPaymentMethods::NotFound
      AutoTopups.pause(@db, wallet_id, "card_removed")
      nil
    rescue Identity::LimitExceeded => e
      skip(rule, e.code)
    rescue Risk::Refused
      skip(rule, "being_checked")
    end

    def from_bank(rule, amount)
      started = BankTopups::Start.new(@db).call(wallet_id: rule[:wallet_id], bank_account_id: rule[:bank_account_id], amount:,
                                                auto: true) { check(rule, amount) }
      notify(rule[:wallet_id], started.fetch("topup"))
      started
    end

    # A card pays at once or not at all, and the email about the money says so.
    def by_card(rule, amount)
      owner_id = Wallet.find!(@db, rule[:wallet_id])[:owner_id]
      card = SavedPaymentMethods.find!(@db, buyer_id: owner_id, id: rule[:card_id])["stripe_payment_method_id"]
      Topups::Start.new(@db).within(rule[:wallet_id], amount, card, auto: true) { check(rule, amount, card:) }
    end

    def check(rule, amount, **card)
      risk = Risk.check(operation: "top_up", actor: "auto_topup", key: SecureRandom.uuid, amount:, to_wallet_id: rule[:wallet_id],
                        **card)
      risk.enforce!(@db)
      risk.record
    end

    # Try again tomorrow: the cap and the wallet's limits are rolling.
    def skip(rule, reason)
      ran(rule[:wallet_id], skipped_reason: reason)
      nil
    end

    def ran(wallet_id, **changes) = @db[TABLE].where(wallet_id:).update(last_run_at: Sequel::CURRENT_TIMESTAMP, **changes)

    def spent(wallet_id)
      @db[Topups::TABLE].where(wallet_id:, auto: true, status: %w[PENDING SUCCEEDED])
                        .where(Sequel.lit("created_at > now() - INTERVAL '30 days'")).sum(:amount).to_i
    end

    # Banks ask that people hear of a debit nobody pressed a button for.
    def notify(wallet_id, topup)
      owner = BuyerAccounts.find_row!(@db, Wallet.find!(@db, wallet_id)[:owner_id])
      bank = @db[BankAccounts::TABLE].where(id: topup["bank_account_id"]).first
      BuyerAccounts.notify(@db, owner, "auto_top_up", topup["id"], amount_minor: topup["amount_minor"],
                                                                   currency: topup["currency"], bank_name: bank[:bank_name],
                                                                   last4: bank[:last4], at: Time.now.utc.iso8601)
    end
  end
end
