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

      define("bank_account_added", "security", needs: %w[bank_name last4]) do |d, links|
        bank = Format.bank(d["bank_name"], d["last4"])
        Content.new(
          subject: "A bank account was linked to your wallet", preview: "#{bank} can now top up your wallet.",
          eyebrow: "Security", title: "Bank account linked",
          blocks: [[:text, "You agreed that jwallet may take money from #{bank} for the top-ups you ask for, and for automatic " \
                           "top-ups if you turn them on. Unlink it at any time to end this."],
                   [:button, "See your bank accounts", links.cards],
                   [:note, "Not you? Unlink the account, then sign out of all devices under Account."]],
          reason: SECURITY_REASON
        )
      end

      define("bank_account_removed", "security", needs: %w[bank_name last4]) do |d, links|
        bank = Format.bank(d["bank_name"], d["last4"])
        Content.new(
          subject: "A bank account was unlinked from your wallet", preview: "#{bank} can no longer be used.",
          eyebrow: "Security", title: "Bank account unlinked",
          blocks: [[:text, "#{bank} can no longer top up your wallet. Money already on its way still arrives."],
                   [:button, "See your bank accounts", links.cards],
                   [:note, "Not you? Sign out of all devices under Account."]],
          reason: SECURITY_REASON
        )
      end

      define("passkey_added", "security", needs: %w[device]) do |d, links|
        Content.new(
          subject: "A passkey was added to your wallet", preview: "#{d['device']} can now open your wallet.",
          eyebrow: "Security", title: "Passkey added",
          blocks: [[:text, "Your wallet now opens with the face, finger or screen lock you use on this device: #{d['device']}."],
                   [:button, "See your passkeys", links.account],
                   [:note, "Not you? Remove the passkey, then sign out of all devices. Both are under Account."]],
          reason: SECURITY_REASON
        )
      end

      define("passkey_removed", "security", needs: %w[device]) do |d, links|
        Content.new(
          subject: "A passkey was removed from your wallet", preview: "The passkey made on #{d['device']} no longer works.",
          eyebrow: "Security", title: "Passkey removed",
          blocks: [[:text, "The passkey made on this device no longer opens your wallet: #{d['device']}. You can still sign in " \
                           "with an emailed code."],
                   [:button, "See your passkeys", links.account],
                   [:note, "Not you? Sign out of all devices under Account."]],
          reason: SECURITY_REASON
        )
      end

      define("new_browser", "security", needs: %w[at]) do |d, links|
        Content.new(
          subject: "Your wallet was opened in a new browser", preview: "If this was you, there is nothing to do.",
          eyebrow: "Security", title: "New sign-in",
          blocks: [[:text, "Somebody signed in to your wallet from a browser you have not used before. " \
                           "If this was you, there is nothing to do."],
                   [:rows, [["When", Format.time(d["at"])]]], [:button, "Check your account", links.account],
                   [:note, "Not you? Sign out of all devices under Account, and check who can read your email: " \
                           "that is where your sign-in codes go."]],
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
