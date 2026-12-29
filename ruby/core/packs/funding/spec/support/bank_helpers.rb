# frozen_string_literal: true

# Buyers with accounts, linked banks, and what Stripe reports about them.
module BankHelpers
  def new_buyer(verified: true)
    id = SecureRandom.uuid
    db[BuyerAccounts::ACCOUNTS].insert(buyer_id: id, email: "#{id}@example.com", stripe_customer_id: "cus_#{id[0, 8]}")
    verify_buyer(id) if verified
    id
  end

  def link_bank(buyer_id, fingerprint: SecureRandom.hex(8))
    BankAccounts.record(db, buyer_id:, stripe_payment_method_id: "pm_#{SecureRandom.hex(8)}", bank_name: "Maple Bank",
                            last4: "6789", account_type: "checking", fingerprint:).fetch("id")
  end

  def start_bank_topup(wallet_id, bank_account_id, amount)
    BankTopups.start(db, actor: "spec", key: SecureRandom.uuid, wallet_id:, bank_account_id:, amount: usd(amount))
  end

  def pay_shop(wallet_id, amount)
    order_id = new_order(new_merchant, amount)
    Payments.pay_with_wallet(db, actor: "spec", key: SecureRandom.uuid, order_id:, wallet_id:)
  end

  # Stripe's PaymentIntent for the attempt, as the workflow reports it.
  def report(started, status, **extra)
    attempt = started.fetch("payment_attempt")
    intent = {
      "id" => "pi_#{attempt['attempt_id'].delete('-')[0, 24]}", "object" => "payment_intent", "status" => status,
      "amount" => attempt["amount_minor"], "amount_received" => status == "succeeded" ? attempt["amount_minor"] : 0,
      "currency" => "usd", "metadata" => { "jwallet_attempt_id" => attempt["attempt_id"] }
    }.merge(extra)
    Payments::CardPayments.apply_payment_intent(db, attempt_id: attempt["attempt_id"], payment_intent: intent, source: "lookup")
  end

  def bounce(started, code)
    report(started, "canceled", "last_payment_error" => { "code" => code, "message" => "Returned" })
  end

  def ledger_debt(wallet_id)
    id = db[Ledger::ACCOUNTS].where(owner_type: "wallet", owner_id: wallet_id, purpose: "owed").get(:id)
    id ? Ledger.balance(db, id) : 0
  end
end
