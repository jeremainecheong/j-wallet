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
          blocks: [[:text, "The money is safe. It goes back to your jwallet balance, ready for your next payout."],
                   [:text, "Check that your bank details are right so the next one arrives."],
                   [:rows, [["Shop", d["merchant"]], ["Payout number", Format.reference(d["payout_id"])]]],
                   [:button, "Check your payouts", links.payouts]],
          reason: MERCHANT_REASON
        )
      end

      define("payout_slower", "payouts", needs: %w[merchant amount_minor currency payout_id]) do |d, links|
        rows = [["Shop", d["merchant"]], ["Arrives in", "About 2 business days"]]
        rows << ["Instant fee", "#{money(d, 'waived_fee_minor')}, back in your balance"] if d["waived_fee_minor"].to_i.positive?
        Content.new(
          subject: "Your #{money(d)} payout will take a little longer",
          preview: "It could not go instantly, so it is going the usual way, for free.",
          eyebrow: "Payout", title: "This payout is going the usual way", amount: money(d),
          blocks: [[:text, "Your bank could not take it instantly. You do not need to do anything, and it costs you nothing."],
                   [:rows, rows], [:button, "Follow this payout", links.payout(d["payout_id"])]],
          reason: MERCHANT_REASON
        )
      end

      # Someone who gets into an account changes this first, so it tells every
      # owner and cannot be turned off.
      define("payout_account_changed", "security", needs: %w[merchant last4 changed_at]) do |d, links|
        bank = "#{d['bank_name']} ending in #{d['last4']}".strip
        Content.new(
          subject: "The bank account for #{d['merchant']} changed", preview: "Payouts now go to #{bank}.",
          eyebrow: "Security", title: "Your payouts go to a new bank account",
          blocks: [[:rows, [["Shop", d["merchant"]], ["New account", bank], ["Changed", Format.time(d["changed_at"])]]],
                   [:text, "To keep your money safe, we wait a day before the next payout."],
                   [:note, "Was this not you or your team? Put the right bank details back today, before any money leaves, " \
                           "and sign everyone out from your team page."],
                   [:button, "Check your payouts", links.payouts]],
          reason: SECURITY_REASON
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

      define("invoice_paid", "account", needs: %w[merchant amount_minor currency number at]) do |d, links|
        rows = [["Shop", d["merchant"]], ["Paid on", Format.date(d["at"])], ["Invoice", d["number"]]]
        rows.insert(1, ["For", d["description"]]) unless d["description"].to_s.empty?
        Content.new(
          subject: "Receipt for your #{money(d)} jwallet plan", preview: "Paid. Thank you for running your shop on jwallet.",
          eyebrow: "Your plan", title: "Thanks, your plan is paid", amount: money(d),
          blocks: [[:rows, rows], [:button, "See your invoices", links.billing]],
          reason: MERCHANT_REASON
        )
      end

      define("billing_failed", "account", needs: %w[plan]) do |d, links|
        Content.new(
          subject: "We could not charge your card for #{d['plan']}", preview: "Update your card to keep your plan.",
          eyebrow: "Your plan", title: "Your card was not accepted",
          blocks: [[:text, "We could not take the payment for your #{d['plan']} plan. We will try again over two weeks."],
                   [:text, "Your shop keeps taking payments either way. If we still cannot charge your card, you move to the " \
                           "free plan and its rates."],
                   [:button, "Update your card", links.billing]],
          reason: MERCHANT_REASON
        )
      end
    end
  end
end
