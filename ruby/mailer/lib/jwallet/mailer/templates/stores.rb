# frozen_string_literal: true

module Jwallet
  module Mailer
    # Emails about an order somebody placed ahead in a shop's online store.
    module Templates
      define("order_ready", "pickups", needs: %w[merchant number code]) do |d, links|
        rows = [["Order", d["number"]]]
        rows << ["Pick up at", d["address"]] unless d["address"].to_s.empty?
        note = d["pickup_note"].to_s
        Content.new(
          subject: "Order #{d['number']} is ready", preview: "#{d['merchant']} has it waiting for you.",
          eyebrow: "Ready to pick up", title: "Your order is ready",
          blocks: [[:text, "#{d['merchant']} has it waiting for you. Say the number when you get there."], [:rows, rows],
                   (note.empty? ? nil : [:text, note]), [:button, "See your order", links.store_order(d["code"])]].compact,
          reason: d["guest"] ? GUEST_REASON : CHOOSE_REASON
        )
      end

      # Nobody should make the trip for nothing, so this one cannot be turned off.
      define("order_cancelled", "account", needs: %w[merchant number code]) do |d, links|
        Content.new(
          subject: "#{d['merchant']} cancelled order #{d['number']}", preview: "You get your money back.",
          eyebrow: "Order cancelled", title: "Your order was cancelled",
          blocks: [[:text, "#{d['merchant']} could not make order #{d['number']}, so there is nothing to pick up. You get " \
                           "all of your money back, and a separate email says when."],
                   [:button, "See your order", links.store_order(d["code"])]],
          reason: d["guest"] ? GUEST_REASON : BUYER_REASON
        )
      end
    end
  end
end
