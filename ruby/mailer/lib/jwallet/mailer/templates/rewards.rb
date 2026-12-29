# frozen_string_literal: true

module Jwallet
  module Mailer
    # What a shop gave someone for paying.
    module Templates
      # Asked for on the Paid screen by someone who paid without an account.
      # days is how long it waits for them to sign in, nil when it is in their wallet already.
      define("reward_kept", "account", needs: %w[merchant kind]) do |d, links|
        stamps = d["kind"] == "STAMPS"
        earned = Format.money(d["earned_minor"], d["currency"]) unless stamps
        what = stamps ? "a stamp" : "#{earned} back"
        body = if d["days"]
                 "Sign in with this email address within #{d['days']} days and it is yours. No password: we email you a code."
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
    end
  end
end
