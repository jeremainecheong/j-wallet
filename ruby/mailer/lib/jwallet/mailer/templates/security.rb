# frozen_string_literal: true

module Jwallet
  module Mailer
    # Notices about access to an account. These cannot be turned off.
    module Templates
      define("card_added", "security", needs: %w[brand last4]) do |d, links|
        card = Format.card(d["brand"], d["last4"])
        Content.new(
          subject: "A card was added to your wallet", preview: "#{card} is saved for one-tap checkout.",
          eyebrow: "Security", title: "New card saved",
          blocks: [[:text, "#{card} can now be used to pay from your wallet."], [:button, "See your cards", links.cards],
                   [:note, "Not you? Remove the card, then sign out of all devices under Account."]],
          reason: SECURITY_REASON
        )
      end

      define("card_removed", "security", needs: %w[brand last4]) do |d, links|
        card = Format.card(d["brand"], d["last4"])
        Content.new(
          subject: "A card was removed from your wallet", preview: "#{card} can no longer be used.",
          eyebrow: "Security", title: "Card removed",
          blocks: [[:text, "#{card} can no longer be used to pay from your wallet. Past payments stay in your activity."],
                   [:button, "See your cards", links.cards],
                   [:note, "Not you? Sign out of all devices under Account."]],
          reason: SECURITY_REASON
        )
      end

      define("signed_out_everywhere", "security") do |_, links|
        Content.new(
          subject: "You were signed out on every device", preview: "Sign in again with a new code.",
          eyebrow: "Security", title: "Signed out everywhere",
          blocks: [[:text, "Every phone and browser that was signed in to your wallet is now signed out. " \
                           "Your balance and cards are unchanged."],
                   [:button, "Sign in again", links.wallet]],
          reason: SECURITY_REASON
        )
      end

      define("api_key_created", "security", needs: %w[merchant prefix]) do |d, links|
        Content.new(
          subject: "A new API key was created for #{d['merchant']}", preview: "It starts with #{d['prefix']}.",
          eyebrow: "Security", title: "New API key",
          blocks: [[:text, "Anyone holding this key can take payments and issue refunds for #{d['merchant']}."],
                   [:rows, [["Key starts with", d["prefix"]]]], [:button, "Open your dashboard", links.dashboard],
                   [:note, "Did your team not create it? Revoke it now."]],
          reason: MERCHANT_REASON
        )
      end
    end
  end
end
