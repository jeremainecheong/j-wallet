# frozen_string_literal: true

module Billing
  # The account's Stripe invoices. When one is paid by card the money lands in
  # the platform's Stripe balance, so it is booked like any other charge:
  # stripe_pending -> subscription_revenue. Recon then finds the charge in
  # both places, and the settlement job moves it to available.
  class Invoices
    def self.to_h(row)
      { "id" => row[:stripe_invoice_id], "number" => row[:number], "status" => row[:status].downcase,
        "amount_due" => row[:amount_due], "amount_paid" => row[:amount_paid], "currency" => row[:currency],
        "description" => row[:description], "hosted_url" => row[:hosted_url], "pdf_url" => row[:pdf_url],
        "issued_at" => row[:issued_at], "paid_at" => row[:paid_at], "next_attempt_at" => row[:next_attempt_at] }
    end

    def initialize(db)
      @db = db
    end

    def apply(snapshot:, observed_at:)
      Jwallet::Shared::Db.transaction(@db) do
        account_id = @db[ACCOUNTS].where(stripe_customer_id: snapshot.fetch("customer")).get(:id) or next
        row = store(account_id, snapshot, observed_at)
        book(row) if row[:status] == "PAID" && row[:amount_charged].positive? && row[:journal_id].nil?
        { "account_id" => account_id, "status" => row[:status].downcase }
      end
    end

    private

    def store(account_id, snapshot, observed_at)
      stripe_invoice_id = snapshot.fetch("id")
      @db[INVOICES].insert_conflict(target: :stripe_invoice_id).insert(
        account_id:, stripe_invoice_id:, status: "DRAFT", amount_due: 0, amount_paid: 0,
        currency: snapshot.fetch("currency").upcase, issued_at: Time.at(snapshot.fetch("created")).utc,
        observed_at: Time.at(0).utc
      )
      row = @db[INVOICES].where(stripe_invoice_id:).for_update.first
      return row if observed_at < row[:observed_at]

      @db[INVOICES].where(id: row[:id]).update(observed_at:, **fields(snapshot))
      @db[INVOICES].where(id: row[:id]).first
    end

    def fields(snapshot)
      { number: snapshot["number"], status: snapshot.fetch("status").upcase, amount_due: snapshot.fetch("amount_due"),
        amount_paid: snapshot.fetch("amount_paid"), description: snapshot["description"].to_s,
        hosted_url: snapshot["hosted_url"], pdf_url: snapshot["pdf_url"], next_attempt_at: time(snapshot["next_attempt_at"]),
        stripe_payment_intent_id: snapshot["payment_intent_id"], amount_charged: snapshot.fetch("amount_charged"),
        paid_at: time(snapshot["paid_at"]) }
    end

    def book(row)
      journal_id = Ledger.post(@db, kind: "subscription_invoice", reference_type: "billing.invoice", reference_id: row[:id],
                                    currency: row[:currency], entries: [
                                      [Ledger.platform_account(@db, "stripe_pending", row[:currency]), -row[:amount_charged]],
                                      [Ledger.platform_account(@db, "subscription_revenue", row[:currency]), row[:amount_charged]]
                                    ])
      @db[INVOICES].where(id: row[:id]).update(journal_id:)
      Accounts.merchant_ids(@db, row[:account_id]).each do |merchant_id|
        Jwallet::Shared::Outbox.append(@db, topic: EVENTS_TOPIC, partition_key: merchant_id, event_type: "billing.invoice_paid",
                                            payload: { merchant_id:, invoice_id: row[:stripe_invoice_id], number: row[:number],
                                                       amount_minor: row[:amount_paid], currency: row[:currency],
                                                       invoice_url: row[:hosted_url] })
      end
    end

    def time(unix) = unix && Time.at(unix).utc
  end
end
