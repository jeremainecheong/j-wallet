# frozen_string_literal: true

module Jwallet
  module Mailer
    # Emails about a buyer's wallet.
    module Templates
      CHOOSE_REASON = "Choose which emails you get in your wallet, under Account."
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
        rows += d["taxes"].to_a.map do |tax|
          ["Includes #{tax['name']} #{Format.percent(tax['percent_ppm'])}", Format.money(tax["amount_minor"], d["currency"])]
        end
        rows << ["Tax number", d["tax_number"]] unless d["tax_number"].to_s.empty?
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
          reason: d["guest"] ? GUEST_REASON : CHOOSE_REASON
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

      # Asked for on the Paid screen by someone who paid without an account.
      # days is how long it waits for them to sign in, nil when it is in their wallet already.
      define("reward_kept", "account", needs: %w[merchant kind]) do |d, links|
        stamps = d["kind"] == "STAMPS"
        earned = Format.money(d["earned_minor"], d["currency"]) unless stamps
        what = stamps ? "a stamp" : "#{earned} back"
        body = if d["days"]
                 "Sign in with this email address within #{d['days']} days and it is yours. There is no password: we email you a code."
               else
                 "It is in your wallet, ready for your next visit."
               end
        rule = if stamps
                 "Visit number #{d['every']} is on them. Pay any way you like and you get your stamp."
               else
                 "Pay any way you like and you earn more. Spend it on your next visit there."
               end
        Content.new(
          subject: "You earned #{what} at #{d['merchant']}", preview: body, eyebrow: "Your reward",
          title: stamps ? "Your stamp from #{d['merchant']}" : "To spend at #{d['merchant']}", amount: earned,
          blocks: [[:text, body], [:text, rule], [:button, d["days"] ? "Keep my reward" : "Open your wallet", links.wallet]],
          reason: GUEST_REASON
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
          reason: CHOOSE_REASON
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
        rows = [["From", d["counterparty"]], ["Date", Format.time(d["at"])]]
        rows << ["For", d["note"]] unless d["note"].to_s.empty?
        rows << ["So far", "#{d['paid']} of #{d['asked']} have paid"] if d["asked"].to_i > 1
        requested = d["asked"].to_i.positive?
        Content.new(
          subject: requested ? "#{d['counterparty']} paid you #{money(d)}" : "#{d['counterparty']} sent you #{money(d)}",
          preview: "It is in your wallet now.", eyebrow: requested ? "Request paid" : "Money in",
          title: "You have been paid", amount: money(d),
          blocks: [[:rows, rows], [:button, "Open your wallet", requested ? links.requests : links.wallet]],
          reason: CHOOSE_REASON
        )
      end

      define("money_sent", "transfers", needs: %w[amount_minor currency at counterparty]) do |d, links|
        Content.new(
          subject: "You sent #{money(d)} to #{d['counterparty']}", preview: "It has arrived.",
          eyebrow: "Money out", title: "Your money has arrived", amount: money(d),
          blocks: [[:rows, [["To", d["counterparty"]], ["Date", Format.time(d["at"])],
                            (["For", d["note"]] unless d["note"].to_s.empty?)].compact],
                   [:button, "See your activity", links.activity],
                   [:note, "Not you? Open Account in your wallet and sign out of all devices."]],
          reason: CHOOSE_REASON
        )
      end

      define("pot_goal_reached", "savings", needs: %w[amount_minor currency pot pot_id since]) do |d, links|
        Content.new(
          subject: "You reached your goal for #{d['pot']}", preview: "#{money(d)} is saved.",
          eyebrow: "Savings", title: "You did it", amount: money(d),
          blocks: [[:text, "#{d['pot']} is full. Move the money back to your balance when you need it, or keep going."],
                   [:rows, [["Pot", d["pot"]], ["Started", Format.date(d["since"])]]],
                   [:button, "See the pot", links.pot(d["pot_id"])]],
          reason: CHOOSE_REASON
        )
      end

      # Being asked for money. The reader may not know the asker or us, so it
      # says who asks, that nothing happens by itself, and how to stop it.
      ASKED = lambda do |d, links, words|
        shop = d["merchant"].to_s
        rows = [["From", d["requester"]]]
        rows << ["For", d["note"]] unless d["note"].to_s.empty?
        rows << ["Paid at", shop] unless shop.empty?
        rows << ["Pay by", Format.date(d["expires_at"])]
        start = "You can open a free wallet with this address and pay from there." if d["new_here"]
        Content.new(
          subject: words[:subject], preview: "Nothing is paid until you say so.", eyebrow: words[:eyebrow], title: words[:title],
          amount: money(d),
          blocks: [[:rows, rows], *([[:text, start]] if start),
                   [:button, "See the request", links.request(d["request_id"])],
                   [:note, "Do not know #{d['requester']}? Open the request and choose Block to never hear from them again."]],
          reason: d["new_here"] ? "#{d['requester']} entered this address to ask you for money." : CHOOSE_REASON
        )
      end

      define("money_requested", "requests", needs: %w[amount_minor currency requester request_id expires_at]) do |d, links|
        ASKED.call(d, links, { subject: "#{d['requester']} asks you for #{money(d)}", eyebrow: "Request",
                               title: "Can you pay your share?" })
      end

      define("request_reminder", "requests", needs: %w[amount_minor currency requester request_id expires_at]) do |d, links|
        ASKED.call(d, links, { subject: "Reminder: #{money(d)} for #{d['requester']}", eyebrow: "Reminder",
                               title: "Still waiting for your share" })
      end

      define("request_declined", "requests", needs: %w[amount_minor currency counterparty]) do |d, links|
        what = [d["note"], d["merchant"]].find { !it.to_s.empty? }
        Content.new(
          subject: "#{d['counterparty']} declined your request", preview: "They will not be paying #{money(d)}.",
          eyebrow: "Request declined", title: "They said no", amount: money(d),
          blocks: [[:rows, [["Asked", d["counterparty"]], (["For", what] if what)].compact],
                   [:button, "See your requests", links.requests]],
          reason: CHOOSE_REASON
        )
      end
    end
  end
end
