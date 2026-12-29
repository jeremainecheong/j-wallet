# frozen_string_literal: true

module Jwallet
  module Mailer
    # Downloading your data and deleting your account.
    module Templates
      CONFIRMING = { "download" => ["download your data", "a file with everything we hold about you"],
                     "delete" => ["delete your account", "the end of your jwallet account"] }.freeze

      define("confirm_code", "sign_in", needs: %w[action], secrets: %w[code]) do |d, _|
        code = d.fetch("code")
        doing, what = CONFIRMING.fetch(d["action"])
        Content.new(
          subject: "#{code} is your code to #{doing}", preview: "Use it within 10 minutes.",
          eyebrow: "Security", title: "Confirm it is you",
          blocks: [[:text, "Enter this code to #{doing}."], [:code, code], [:text, "It works once, for 10 minutes."],
                   [:note, "Did not ask for this? Someone who can open your wallet asked for #{what}. Do not share the code, " \
                           "and sign out of all devices under Account."]],
          reason: SECURITY_REASON
        )
      end

      define("deletion_scheduled", "security", needs: %w[due_at]) do |d, links|
        day = Format.date(d["due_at"])
        Content.new(
          subject: "Your account will be deleted on #{day}", preview: "You can change your mind until then.",
          eyebrow: "Account", title: "Your account will be deleted",
          blocks: [[:text, "On #{day} we delete your jwallet account and what we know about you. Until then it works as before " \
                           "and you can keep it."],
                   [:text, "Records of your payments stay, without your name or address on them."],
                   [:button, "Keep my account", links.account],
                   [:note, "Did not ask for this? Keep the account, then sign out of all devices. Both are under Account."]],
          reason: SECURITY_REASON
        )
      end

      define("deletion_cancelled", "security") do |_, links|
        Content.new(
          subject: "Your account stays", preview: "It will not be deleted.", eyebrow: "Account", title: "Your account stays",
          blocks: [[:text, "It will not be deleted, and nothing in it has changed."],
                   [:button, "Open your wallet", links.wallet]],
          reason: SECURITY_REASON
        )
      end

      HELD_BY = { "money_left" => "There is money in your wallet or a savings pot. Spend it or send it to someone.",
                  "money_owed" => "Your wallet owes money. Add enough to pay it back.",
                  "payment_under_way" => "A payment is not finished yet.",
                  "top_up_under_way" => "A top-up is still on its way.",
                  "refund_under_way" => "A refund is still on its way to you.",
                  "dispute_open" => "Your bank is still looking into a payment you questioned.",
                  "subscription_open" => "You still have a subscription at a shop. End it first.",
                  "account_stopped" => "Our support team is looking into your account." }.freeze

      define("deletion_held", "security", needs: %w[blockers]) do |d, links|
        reasons = d["blockers"].filter_map { HELD_BY[it] }.map { [:text, it] }
        Content.new(
          subject: "Your account is not deleted yet", preview: "Something about money has to be settled first.",
          eyebrow: "Account", title: "Not deleted yet",
          blocks: [[:text, "You asked us to delete your account. Something has to be settled first:"], *reasons,
                   [:text, "We try again every day, and delete it once nothing is open."],
                   [:button, "Open your account", links.account]],
          reason: SECURITY_REASON
        )
      end
    end
  end
end
