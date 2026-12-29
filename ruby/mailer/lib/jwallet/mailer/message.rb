# frozen_string_literal: true

module Jwallet
  module Mailer
    # An email before it is laid out: what it says, in order. Layout turns
    # one into HTML and plain text, so the two always say the same thing and
    # escaping happens in one place.
    #
    # Blocks are [:text, string], [:rows, [[label, value], ...]],
    # [:code, string], [:button, label, url], [:link, label, url] or [:note, string].
    #
    # stop_url is where a mail app's own "unsubscribe" button posts to, for
    # emails that are not about something the reader did.
    Content = Data.define(:subject, :preview, :eyebrow, :title, :amount, :blocks, :reason, :stop_url) do
      def initialize(subject:, preview:, eyebrow:, title:, blocks:, reason:, amount: nil, stop_url: nil) = super
    end

    # Ready to hand to a provider.
    Message = Data.define(:id, :to, :from, :reply_to, :subject, :preview, :html, :text, :stop_url) do
      def initialize(stop_url: nil, **) = super

      # One tap in Gmail, Apple Mail and others (RFC 8058).
      def headers
        return {} unless stop_url

        { "List-Unsubscribe" => "<#{stop_url}>", "List-Unsubscribe-Post" => "List-Unsubscribe=One-Click" }
      end
    end
  end
end
