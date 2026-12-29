# frozen_string_literal: true

module Mutations
  # What a gift card may be refused with, in words for whoever holds it.
  module GiftCardAnswers
    WORDS = {
      "gift_claimed" => "Someone has already saved this gift card to their wallet.",
      "gift_checking" => "The payment for this gift card is still being checked. Try again later.",
      "gift_empty" => "Nothing is left on this gift card.",
      "gift_gone" => "This gift card was cancelled. Ask whoever gave it to you.",
      "gift_other_shop" => "This gift card is for another shop.",
      "gift_not_here" => "Gift cards cannot pay for this."
    }.freeze
  end
end
