# frozen_string_literal: true

module Jwallet
  module Mailer
    # An email before it is laid out: what it says, in order. Layout turns
    # one into HTML and plain text, so the two always say the same thing and
    # escaping happens in one place.
    #
    # Blocks are [:text, string], [:rows, [[label, value], ...]],
    # [:code, string], [:button, label, url] or [:note, string].
    Content = Data.define(:subject, :preview, :eyebrow, :title, :amount, :blocks, :reason) do
      def initialize(subject:, preview:, eyebrow:, title:, blocks:, reason:, amount: nil) = super
    end

    # Ready to hand to a provider.
    Message = Data.define(:id, :to, :from, :reply_to, :subject, :preview, :html, :text)
  end
end
