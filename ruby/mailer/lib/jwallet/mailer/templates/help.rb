# frozen_string_literal: true

module Jwallet
  module Mailer
    # Conversations with support. The link's secret opens the conversation, so
    # it and the answer wait in the queue encrypted.
    module Templates
      HELP_REASON = "Someone entered this address in the jwallet help centre."

      # Says nothing of what was asked: anyone can type anyone's address there.
      define("help_received", "account", needs: %w[reference], secrets: %w[token]) do |d, links|
        Content.new(
          subject: "We got your question (#{d['reference']})", preview: "A person will read it and answer by email.",
          eyebrow: "Help", title: "We got your question",
          blocks: [[:text, "A person will read it and answer at this address."],
                   [:rows, [["Your reference", d["reference"]]]],
                   [:button, "See or add to it", links.help(d.fetch("token"))],
                   [:note, "This link opens your conversation without signing in, so do not pass it on. " \
                           "Did not write to us? You can ignore this email."]],
          reason: HELP_REASON
        )
      end

      define("help_reply", "account", needs: %w[reference], secrets: %w[token answer]) do |d, links|
        paragraphs = d.fetch("answer").split(/\n{2,}/).map { [:text, it] }
        Content.new(
          subject: "An answer to your question (#{d['reference']})", preview: "jwallet support wrote back to you.",
          eyebrow: "Help", title: "We wrote back",
          blocks: [*paragraphs, [:button, "Reply", links.help(d.fetch("token"))],
                   [:note, "Use the button to reply; nobody reads answers to this email. We never ask for a sign-in code, a " \
                           "password or a full card number."]],
          reason: HELP_REASON
        )
      end
    end
  end
end
