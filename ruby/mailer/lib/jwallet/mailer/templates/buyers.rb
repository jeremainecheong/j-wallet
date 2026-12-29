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
        rows += d["payments"].map do |leg|
          source = leg["method"] == "WALLET" ? "Wallet balance" : Format.card(leg["brand"], leg["last4"])
          [d["payments"].one? ? "Paid with" : source,
           d["payments"].one? ? source : Format.money(leg["amount_minor"], d["currency"])]
        end
        rows << ["Receipt number", Format.reference(d["order_id"])]
        Content.new(
          subject: "Your receipt from #{d['merchant']}", preview: "You paid #{money(d)}.",
          eyebrow: "Receipt", title: "Paid to #{d['merchant']}", amount: money(d),
          blocks: [[:rows, rows], (d["guest"] ? nil : [:button, "See it in your wallet", links.activity]),
                   [:note, "Something wrong with the order? Ask #{d['merchant']} first. They can refund you directly."]].compact,
          reason: d["guest"] ? GUEST_REASON : "Choose which receipts you get in your wallet, under Account."
        )
      end

      define("refund", "refunds", needs: %w[merchant amount_minor currency refunded_at order_id method]) do |d, links|
        wallet = d["method"] == "WALLET"
        place = wallet ? "Wallet balance" : Format.card(d["brand"], d["last4"])
        body = if wallet
                 "It is in your wallet now, ready to spend."
               else
                 "Banks usually take 5 to 10 days to show it on your statement."
               end
        Content.new(
          subject: "#{d['merchant']} refunded you #{money(d)}", preview: body,
          eyebrow: "Refund", title: "Money back from #{d['merchant']}", amount: money(d),
          blocks: [[:text, body],
                   [:rows, [["Refunded to", place], ["Date", Format.time(d["refunded_at"])],
                            ["Receipt number", Format.reference(d["order_id"])]]],
                   (d["guest"] ? nil : [:button, "See it in your wallet", links.activity])].compact,
          reason: d["guest"] ? GUEST_REASON : "Choose which emails you get in your wallet, under Account."
        )
      end

      TOP_UP_SOURCE = lambda do |d|
        d["bank_name"] ? Format.bank(d["bank_name"], d["last4"]) : Format.card(d["brand"], d["last4"])
      end

      define("top_up", "transfers", needs: %w[amount_minor currency at]) do |d, links|
        Content.new(
          subject: "You added #{money(d)} to your wallet", preview: "It is ready to spend.",
          eyebrow: "Top-up", title: "Your wallet is topped up", amount: money(d),
          blocks: [[:rows, [["From", TOP_UP_SOURCE.call(d)], ["Date", Format.time(d["at"])]]],
                   [:button, "Open your wallet", links.wallet]],
          reason: "Choose which emails you get in your wallet, under Account."
        )
      end

      define("auto_top_up", "transfers", needs: %w[amount_minor currency at bank_name last4]) do |d, links|
        Content.new(
          subject: "Your wallet is topping itself up with #{money(d)}", preview: "Your balance ran low.",
          eyebrow: "Automatic top-up", title: "On its way from your bank", amount: money(d),
          blocks: [[:text, "Your balance ran low, so we are adding money the way you asked us to. Make sure your bank has it."],
                   [:rows, [["From", TOP_UP_SOURCE.call(d)], ["Date", Format.time(d["at"])]]],
                   [:button, "Change or turn this off", links.cards]],
          reason: "Choose which emails you get in your wallet, under Account."
        )
      end

      # Why a top-up came back, in words for the person whose bank it is.
      RETURN_REASONS = Hash.new("The payment was sent back").merge(
        "insufficient_funds" => "There was not enough money in the account", "account_closed" => "The account is closed",
        "no_account" => "The bank could not find the account",
        "incorrect_account_details" => "The bank could not find the account",
        "debit_not_authorized" => "The bank says the payment was not allowed"
      ).freeze

      define("top_up_returned", "account", needs: %w[amount_minor currency at return_code owed_minor]) do |d, links|
        owes = d["owed_minor"].to_i.positive?
        owed = Format.money(d["owed_minor"], d["currency"])
        body = if owes
                 "You had already spent some of it, so you owe #{owed}. The next money you add pays that first. " \
                   "There is no fee from us."
               else
                 "We took back what we had added to your wallet. You owe nothing, and there is no fee from us."
               end
        Content.new(
          subject: "Your #{money(d)} top-up came back", preview: owes ? "You owe #{owed}." : "You owe nothing.",
          eyebrow: "Top-up", title: "Your top-up came back", amount: money(d),
          blocks: [[:text, "#{RETURN_REASONS[d['return_code']]}. #{body}"],
                   [:rows, [["From", TOP_UP_SOURCE.call(d)], ["Date", Format.time(d["at"])]]],
                   [:button, owes ? "Add money by card" : "Open your wallet", links.wallet]],
          reason: BUYER_REASON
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
