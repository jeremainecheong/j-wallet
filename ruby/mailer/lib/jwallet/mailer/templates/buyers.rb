# frozen_string_literal: true

module Jwallet
  module Mailer
    # Emails about a buyer's wallet.
    module Templates
      GUEST_REASON = "You are getting this because this address was given when paying. We will not use it for anything else."

      define("welcome", "account") do |_, links|
        Content.new(
          subject: "Welcome to jwallet", preview: "Your wallet is open.", eyebrow: "Welcome", title: "Your wallet is open",
          blocks: [[:text, "Add a card and checkout takes one tap. Top up and you can send money to anyone with their email."],
                   [:text, "There is no password. Each time you sign in, we email you a code."],
                   [:button, "Open your wallet", links.wallet]],
          reason: BUYER_REASON
        )
      end

      define("receipt", "receipts", needs: %w[merchant amount_minor currency paid_at order_id payments]) do |d, links|
        rows = [["Date", Format.time(d["paid_at"])]]
        rows << ["Shop reference", d["merchant_reference"]] unless d["merchant_reference"].to_s.empty?
        reward = d["reward_minor"].to_i
        paid = d["payments"].reject { it["amount_minor"].zero? }
        if reward.positive?
          rows << ["Price", Format.money(d["amount_minor"] + reward, d["currency"])]
          rows << ["Your reward", "-#{Format.money(reward, d['currency'])}"]
        end
        rows += paid.map do |leg|
          source = leg["method"] == "WALLET" ? "Wallet balance" : Format.card(leg["brand"], leg["last4"])
          paid.one? ? ["Paid with", source] : [source, Format.money(leg["amount_minor"], d["currency"])]
        end
        rows << ["Receipt number", Format.reference(d["order_id"])]
        Content.new(
          subject: "Your receipt from #{d['merchant']}",
          preview: paid.empty? ? "Your reward covered it." : "You paid #{money(d)}.",
          eyebrow: "Receipt", title: "Paid to #{d['merchant']}", amount: money(d),
          blocks: [[:rows, rows], (d["guest"] ? nil : [:button, "See it in your wallet", links.activity]),
                   [:note, "Something wrong with the order? Ask #{d['merchant']} first. They can refund you directly."]].compact,
          reason: d["guest"] ? GUEST_REASON : "Choose which receipts you get in your wallet, under Account."
        )
      end

      define("refund", "refunds", needs: %w[merchant amount_minor currency refunded_at order_id method]) do |d, links|
        next reward_returned(d, links) if d["amount_minor"].zero?

        wallet = d["method"] == "WALLET"
        body = if wallet
                 "It is in your wallet now, ready to spend."
               else
                 "Banks usually take 5 to 10 days to show it on your statement."
               end
        rows = [["Refunded to", wallet ? "Wallet balance" : Format.card(d["brand"], d["last4"])]]
        rows << ["Back to your reward", Format.money(d["reward_minor"], d["currency"])] if d["reward_minor"].to_i.positive?
        Content.new(
          subject: "#{d['merchant']} refunded you #{money(d)}", preview: body,
          eyebrow: "Refund", title: "Money back from #{d['merchant']}", amount: money(d),
          blocks: [[:text, body],
                   [:rows, [*rows, ["Date", Format.time(d["refunded_at"])], ["Receipt number", Format.reference(d["order_id"])]]],
                   (d["guest"] ? nil : [:button, "See it in your wallet", links.activity])].compact,
          reason: d["guest"] ? GUEST_REASON : "Choose which emails you get in your wallet, under Account."
        )
      end

      # A refund of something a reward had paid for: no money moves.
      def self.reward_returned(data, links)
        body = "Your reward had paid for this, so it is yours to use there again."
        Content.new(
          subject: "Your reward at #{data['merchant']} is back", preview: body, eyebrow: "Refund", title: "Your reward is back",
          amount: Format.money(data["reward_minor"], data["currency"]),
          blocks: [[:text, body],
                   [:rows, [["Date", Format.time(data["refunded_at"])], ["Receipt number", Format.reference(data["order_id"])]]],
                   [:button, "Open your wallet", links.wallet]],
          reason: "Choose which emails you get in your wallet, under Account."
        )
      end

      define("top_up", "transfers", needs: %w[amount_minor currency at]) do |d, links|
        Content.new(
          subject: "You added #{money(d)} to your wallet", preview: "It is ready to spend.",
          eyebrow: "Top-up", title: "Your wallet is topped up", amount: money(d),
          blocks: [[:rows, [["From", Format.card(d["brand"], d["last4"])], ["Date", Format.time(d["at"])]]],
                   [:button, "Open your wallet", links.wallet]],
          reason: "Choose which emails you get in your wallet, under Account."
        )
      end

      define("money_received", "transfers", needs: %w[amount_minor currency at counterparty]) do |d, links|
        Content.new(
          subject: "#{d['counterparty']} sent you #{money(d)}", preview: "It is in your wallet now.",
          eyebrow: "Money in", title: "You have been paid", amount: money(d),
          blocks: [[:rows, [["From", d["counterparty"]], ["Date", Format.time(d["at"])]]],
                   [:button, "Open your wallet", links.wallet]],
          reason: "Choose which emails you get in your wallet, under Account."
        )
      end

      define("money_sent", "transfers", needs: %w[amount_minor currency at counterparty]) do |d, links|
        Content.new(
          subject: "You sent #{money(d)} to #{d['counterparty']}", preview: "It has arrived.",
          eyebrow: "Money out", title: "Your money has arrived", amount: money(d),
          blocks: [[:rows, [["To", d["counterparty"]], ["Date", Format.time(d["at"])]]],
                   [:button, "See your activity", links.activity],
                   [:note, "Not you? Open Account in your wallet and sign out of all devices."]],
          reason: "Choose which emails you get in your wallet, under Account."
        )
      end
    end
  end
end
