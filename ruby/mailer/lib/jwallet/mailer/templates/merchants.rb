# frozen_string_literal: true

module Jwallet
  module Mailer
    # Emails to the people behind a shop.
    module Templates
      define("payout_paid", "payouts", needs: %w[merchant amount_minor currency at payout_id]) do |d, links|
        Content.new(
          subject: "#{money(d)} is in your bank", preview: "Your payout for #{d['merchant']} has arrived.",
          eyebrow: "Payout", title: "Your payout has arrived", amount: money(d),
          blocks: [[:rows, [["Shop", d["merchant"]], ["Paid on", Format.date(d["at"])],
                            ["Payout number", Format.reference(d["payout_id"])]]],
                   [:button, "See what is in it", links.payout(d["payout_id"])]],
          reason: MERCHANT_REASON
        )
      end

      define("payout_failed", "account", needs: %w[merchant amount_minor currency payout_id]) do |d, links|
        Content.new(
          subject: "Your #{money(d)} payout did not go through", preview: "Your money is safe. Check your bank details.",
          eyebrow: "Payout", title: "Your bank turned this payout away", amount: money(d),
          blocks: [[:text, "The money is safe. It goes back to your jwallet balance and we try again with your next payout."],
                   [:text, "Check that your bank details are right so the next one arrives."],
                   [:rows, [["Shop", d["merchant"]], ["Payout number", Format.reference(d["payout_id"])]]],
                   [:button, "Check your payouts", links.payouts]],
          reason: MERCHANT_REASON
        )
      end

      DISPUTE_REASONS = {
        "fraudulent" => "They say they did not make this payment", "product_not_received" => "They say it never arrived",
        "product_unacceptable" => "They say it was not as described", "duplicate" => "They say they were charged twice",
        "subscription_canceled" => "They say they had cancelled", "credit_not_processed" => "They say a refund never came",
        "unrecognized" => "They do not recognise the payment"
      }.freeze

      define("dispute_opened", "account", needs: %w[merchant amount_minor currency reason dispute_id]) do |d, links|
        due = d["evidence_due_by"]
        rows = [["Shop", d["merchant"]], ["Why", DISPUTE_REASONS.fetch(d["reason"], "They asked their bank for the money back")]]
        rows << ["Answer by", Format.time(due)] if due
        Content.new(
          subject: due ? "Answer a #{money(d)} dispute by #{Format.date(due)}" : "A customer disputed #{money(d)}",
          preview: "Send your evidence to keep the money.",
          eyebrow: "Dispute", title: "A customer disputed a payment", amount: money(d),
          blocks: [[:rows, rows],
                   [:text,
                    "We are holding the money until their bank decides. If you do not answer in time, it goes back to them."],
                   [:button, "Send your evidence", links.dispute(d["dispute_id"])]],
          reason: MERCHANT_REASON
        )
      end

      DISPUTE_RESULTS = {
        "WON" => ["You won the dispute", "The money we were holding is back in your balance."],
        "LOST" => ["The bank sided with the customer", "The money has gone back to them."],
        "ACCEPTED" => ["The dispute is closed", "You accepted it, so the money has gone back to the customer."],
        "WARNING_CLOSED" => ["The dispute is closed", "The bank dropped its enquiry. Nothing was taken."]
      }.freeze

      define("dispute_closed", "disputes", needs: %w[merchant amount_minor currency disposition dispute_id]) do |d, links|
        title, body = DISPUTE_RESULTS.fetch(d["disposition"], DISPUTE_RESULTS["WARNING_CLOSED"])
        Content.new(
          subject: "#{title}: #{money(d)}", preview: body, eyebrow: "Dispute", title:, amount: money(d),
          blocks: [[:text, body], [:rows, [["Shop", d["merchant"]]]],
                   [:button, "See the dispute", links.dispute(d["dispute_id"])]],
          reason: MERCHANT_REASON
        )
      end
    end
  end
end
