# frozen_string_literal: true

require "securerandom"

# Top-ups from a linked bank account.
#
# Stripe takes about four business days to collect from a bank, and the money
# can come back. So a top-up goes through three moments:
#
#   accepted  Stripe sent the debit. The wallet may get part of the money now
#             (the advance, see BankTopups::Policy); the rest is on its way.
#   cleared   The bank paid. The wallet gets the rest.
#   returned  The bank refused, before or after clearing. What the wallet was
#             given is taken back; if it was spent, the wallet owes it
#             (Wallet::Owed) and the next money in pays that first.
module BankTopups
  TABLE = Topups::TABLE
  ACCOUNTS = BankAccounts::TABLE
  MIN_AMOUNT_MINOR = 1_00
  # On their way at the same time.
  MAX_OPEN = 5
  SHOW_UNPAID = "5 days"
  # Final for the key: a bank must not be debited after its owner was told no.
  REFUSALS = { Identity::LimitExceeded => %i[code message], **Risk::REFUSALS }.freeze

  # One bank account and how much of a top-up from it is usable at once.
  Account = Data.define(:account, :instant_left, :instant_limit)
  Overview = Data.define(:accounts, :arrives_on, :incoming, :unpaid, :held, :owed, :currency, :auto)

  module_function

  # Starts a top-up once per idempotency key. Returns {"topup" =>,
  # "payment_attempt" =>} like Topups.start; the caller runs PaymentWorkflow.
  def start(db, actor:, key:, wallet_id:, bank_account_id:, amount:)
    params = { wallet_id:, bank_account_id:, amount_minor: amount.amount_minor, currency: amount.currency }
    risk = Risk.check(operation: "top_up", actor:, key:, amount:, to_wallet_id: wallet_id)
    result = Idempotency.settle(db, actor:, operation: "bank_topups.start", key:, params:, refusals: REFUSALS) do
      Start.new(db).call(wallet_id:, bank_account_id:, amount:) { risk.enforce!(db) }
    end
    risk.record(result.dig("payment_attempt", "attempt_id"))
    result
  end

  # Everything the wallet's screens show about bank money.
  def overview(db, wallet_id:)
    wallet = Wallet.find!(db, wallet_id)
    accounts = BankAccounts.list(db, buyer_id: wallet[:owner_id])
    policy = Policy.new(db, wallet)
    incoming = in_flight(db, wallet_id)
    Overview.new(accounts: accounts.map { |account| Account.new(account:, **policy.instant(account["id"])) },
                 arrives_on: Calendar.arrival(Time.now), incoming:, unpaid: unpaid(db, wallet_id),
                 held: incoming.sum { |t| t["advanced_minor"] },
                 owed: Wallet::Owed.amount(db, wallet_id), currency: wallet[:currency], auto: AutoTopups.find(db, wallet_id))
  end

  def in_flight(db, wallet_id)
    with_bank(db.from(TABLE).where(wallet_id:, status: "PENDING").order(:created_at))
  end

  # What the bank did not pay lately. Nothing had been given ahead, so no
  # movement in the ledger tells the buyer about it.
  def unpaid(db, wallet_id)
    recent = Sequel.lit("returned_at > now() - ?::INTERVAL", SHOW_UNPAID)
    with_bank(db.from(TABLE).where(wallet_id:, status: "RETURNED", return_journal_id: nil).where(recent)
                .reverse(:returned_at).limit(3))
  end

  def with_bank(topups)
    rows = topups.where(method: "BANK").all
    banks = topups.db[ACCOUNTS].where(id: rows.map { it[:bank_account_id] }).to_hash(:id)
    rows.map do |row|
      bank = banks.fetch(row[:bank_account_id])
      Topups.to_h(row).merge("bank_name" => bank[:bank_name], "bank_last4" => bank[:last4])
    end
  end

  # Whether any wallet still owes money for a top-up from this account.
  def owed_from?(db, fingerprint)
    db[TABLE].join(ACCOUNTS, id: :bank_account_id).join(Wallet::Owed::DEBTS, wallet_id: Sequel[:topups][:wallet_id])
             .where(fingerprint:, Sequel[:topups][:status] => "RETURNED").exclude(Sequel[:debts][:amount] => 0).any?
  end
end
