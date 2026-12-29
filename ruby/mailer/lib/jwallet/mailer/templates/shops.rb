# frozen_string_literal: true

module Jwallet
  module Mailer
    # Words from a shop to a customer who agreed to hear from it. The frame
    # says who is speaking, and the way out is always in it.
    module Templates
      define("shop_message", "shops", needs: %w[merchant title body stop_code]) do |d, links|
        shop = d["merchant"]
        paragraphs = d["body"].split(/\n+/).map { [:text, it] }
        paragraphs.unshift([:text, "Hi #{d['name']},"]) if d["name"]
        Content.new(
          subject: d["title"], preview: "#{shop}: #{d['body']}"[0, 140], eyebrow: "From #{shop}", title: d["title"],
          blocks: [*paragraphs, ([:button, "See it", links.pay(d["link_code"])] if d["link_code"]),
                   [:link, "Stop messages from #{shop}", links.stop(d["stop_code"])]].compact,
          reason: "You are getting this because you agreed to hear from #{shop}. They write at most once a week.",
          stop_url: links.stop_at_once(d["stop_code"])
        )
      end
    end
  end
end
