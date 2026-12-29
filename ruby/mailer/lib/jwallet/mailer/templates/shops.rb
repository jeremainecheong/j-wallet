# frozen_string_literal: true

module Jwallet
  module Mailer
    # Words from a shop to a customer who agreed to hear from it. The frame
    # says who is speaking, and the way out is always in it.
    module Templates
      # What this customer has waiting at the shop, as they will find it when paying.
      module RewardWaiting
        module_function

        def blocks(reward, shop)
          return [] unless reward

          lasts = "Yours until #{Format.date(reward['expires_at'])}." if reward["expires_at"]
          [[:text, [headline(reward, shop), lasts].compact.join(" ")]]
        end

        def headline(reward, shop)
          return "You have #{money(reward, 'credit')} waiting to spend at #{shop}." if reward["credit"].positive?

          stamps, needed = reward.values_at("stamps", "needed")
          "You have #{stamps} of #{needed} #{needed == 1 ? 'stamp' : 'stamps'} on your card. When it is full, the next visit " \
            "is on them, up to #{money(reward, 'reward')}."
        end

        def money(reward, key) = Format.money(reward.fetch(key), reward.fetch("currency"))
      end

      define("shop_message", "shops", needs: %w[merchant title body stop_code]) do |d, links|
        shop = d["merchant"]
        paragraphs = d["body"].split(/\n+/).map { [:text, it] }
        paragraphs.unshift([:text, "Hi #{d['name']},"]) if d["name"]
        Content.new(
          subject: d["title"], preview: "#{shop}: #{d['body']}"[0, 140], eyebrow: "From #{shop}", title: d["title"],
          blocks: [*paragraphs, *RewardWaiting.blocks(d["reward"], shop),
                   ([:button, "See it", links.pay(d["link_code"])] if d["link_code"]),
                   [:link, "Stop messages from #{shop}", links.stop(d["stop_code"])]].compact,
          reason: "You are getting this because you agreed to hear from #{shop}. They write at most once a week.",
          stop_url: links.stop_at_once(d["stop_code"])
        )
      end
    end
  end
end
