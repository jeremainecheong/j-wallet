# frozen_string_literal: true

# Automatic top-ups: when the balance drops below a threshold, add a fixed
# amount from one bank account or saved card. At most once a day and never
# more than the monthly cap. A rule pauses itself when the bank or the card
# refuses, and only the buyer can turn it on again.
module AutoTopups
  TABLE = Sequel[:wallet][:auto_topups]
  MIN_MINOR = 1_00
  MAX_THRESHOLD_MINOR = 1_000_00
  MAX_CAP_MINOR = 5_000_00
  # A little under a day, so a daily coffee at nine does not drift later.
  REST = "20 hours"
  SHOWN = %i[wallet_id bank_account_id card_id threshold amount monthly_cap currency status paused_reason skipped_reason].freeze

  module_function

  # Turns automatic top-ups on, or changes them. Calling it is the buyer's
  # agreement to these debits, so it is stamped each time.
  # Give a bank_account_id or a card_id.
  def set(db, wallet_id:, threshold:, amount:, monthly_cap:, bank_account_id: nil, card_id: nil)
    raise Topups::InvalidRequest, "choose one bank account or one card" if bank_account_id.nil? == card_id.nil?

    validate!(threshold, amount, monthly_cap)
    Jwallet::Shared::Db.transaction(db) do
      wallet, = Wallet.lock_for_movement!(db, [wallet_id], "USD")
      check_source!(db, wallet, bank_account_id, card_id)
      rule = { bank_account_id:, card_id:, threshold:, amount:, monthly_cap:, currency: wallet[:currency], status: "ON",
               paused_reason: nil, skipped_reason: nil, last_run_at: nil }
      # Changing a rule does not reset its day of rest.
      changes = rule.except(:last_run_at).merge(agreed_at: Sequel::CURRENT_TIMESTAMP, updated_at: Sequel::CURRENT_TIMESTAMP)
      db[TABLE].insert_conflict(target: :wallet_id, update: changes)
               .insert(wallet_id: wallet[:id], **rule)
    end
    find(db, wallet_id)
  end

  def turn_off(db, wallet_id:)
    db[TABLE].where(wallet_id:).update(status: "OFF", paused_reason: nil, updated_at: Sequel::CURRENT_TIMESTAMP)
  end

  # The source has to be the owner's, and one we may take money from.
  def check_source!(db, wallet, bank_account_id, card_id)
    return SavedPaymentMethods.find!(db, buyer_id: wallet[:owner_id], id: card_id) if card_id

    BankTopups::Policy.new(db, wallet).check_usable!(BankAccounts.find!(db, buyer_id: wallet[:owner_id], id: bank_account_id))
  end
  private_class_method :check_source!

  # The wallet's rule as a Hash, or nil when it is off.
  def find(db, wallet_id)
    row = db[TABLE].where(wallet_id:).exclude(status: "OFF").first or return
    row.slice(*SHOWN).transform_keys(&:to_s)
  end

  # Starts every top-up that is due and returns the payment attempts to run,
  # each committed before the next is looked at. An attempt whose workflow is
  # never started is found by the recovery sweep.
  def run_due(db, limit: 100)
    Run.new(db).call(limit:)
  end

  def stop_for_account(db, bank_account_id)
    db[TABLE].where(bank_account_id:).update(status: "OFF", updated_at: Sequel::CURRENT_TIMESTAMP)
  end

  def pause(db, wallet_id, reason)
    db[TABLE].where(wallet_id:, status: "ON").update(status: "PAUSED", paused_reason: reason, updated_at: Sequel::CURRENT_TIMESTAMP)
  end

  def validate!(threshold, amount, cap)
    unless threshold.between?(MIN_MINOR, MAX_THRESHOLD_MINOR)
      raise Topups::InvalidRequest, "the low balance must be between $1 and $1,000"
    end
    raise Topups::InvalidRequest, "the amount must be at least $1" if amount < BankTopups::MIN_AMOUNT_MINOR
    raise Topups::InvalidRequest, "the monthly limit can be at most $5,000" if cap > MAX_CAP_MINOR
    raise Topups::InvalidRequest, "the monthly limit must cover at least one top-up" if cap < amount
  end
  private_class_method :validate!
end
