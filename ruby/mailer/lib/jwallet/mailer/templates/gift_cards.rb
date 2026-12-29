# frozen_string_literal: true

module Jwallet
  module Mailer
    # A gift card: the present itself, and the copy for whoever bought it.
    module Templates
      define("gift_card", "account", needs: %w[merchant amount_minor currency], secrets: %w[code]) do |d, links|
        from = d["from_name"].to_s.empty? ? "Someone" : d["from_name"]
        hello = d["to_name"].to_s.empty? ? "" : "#{d['to_name']}, "
        words = d["message"].to_s
        Content.new(
          subject: "#{from} sent you #{money(d)} to spend at #{d['merchant']}",
          preview: "It never runs out, and you can spend it bit by bit.",
          eyebrow: "A gift card for you", title: "#{hello}this one is on #{from == 'Someone' ? 'them' : from}", amount: money(d),
          blocks: [(words.empty? ? nil : [:text, "\u201C#{words}\u201D"]),
                   [:text, "Spend it at #{d['merchant']}, all at once or bit by bit. It never runs out."],
                   [:button, "Open your gift card", links.gift_card(d.fetch("code"))],
                   [:note, "Anyone with this link can spend it. Save it to a wallet and it is only yours."]].compact,
          reason: "#{from} entered this address to send you a gift card."
        )
      end

      define("gift_card_bought", "account", needs: %w[merchant amount_minor currency], secrets: %w[code]) do |d, links|
        name = d["to_name"].to_s.empty? ? nil : d["to_name"]
        sent = d["to_email"].to_s
        body = if sent.empty?
                 "Pass this link on to #{name || 'whoever it is for'}. It is the gift card, so share it only with them."
               else
                 "We sent it to #{sent}. If it does not arrive, pass this link on yourself."
               end
        Content.new(
          subject: "Your gift card#{" for #{name}" if name} is ready", preview: "#{money(d)} to spend at #{d['merchant']}.",
          eyebrow: "Gift card", title: "Your gift card is ready", amount: money(d),
          blocks: [[:text, body], [:link, "Open the gift card", links.gift_card(d.fetch("code"))]],
          reason: d["guest"] ? GUEST_REASON : BUYER_REASON
        )
      end
    end
  end
end
