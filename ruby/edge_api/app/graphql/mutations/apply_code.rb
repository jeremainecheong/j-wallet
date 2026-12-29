# frozen_string_literal: true

module Mutations
  # Puts a discount code or a gift card on an order before it is paid. People
  # type both into the same box, and the shape of a gift card's code tells them apart.
  class ApplyCode < CodeMutation
    MAX_LENGTH = 40
    GIFT_CARD = /\A[2-9a-hjkmnp-z]{16}\z/

    description "Use a discount code on an unpaid order, in place of any it has, or a gift card next to others"

    argument :order_id, ID, required: true
    argument :code, String, required: true

    field :gift_card, Boolean, null: false, description: "The code was a gift card's"

    def resolve(order_id:, code:)
      return failure(:CODE_REFUSED, WORDS.fetch("discount_unknown")) unless code.strip.length.between?(1, MAX_LENGTH)
      return failure(:RATE_LIMITED, "Too many tries. Wait a few minutes.") unless within_limit?(:checkout_code)

      gift = use_gift_card(order_id, code.downcase.gsub(/[\s-]/, "")) and return gift
      core_answer do
        request = V1::ApplyDiscountRequest.new(order_id:, code:, buyer_id: context[:buyer_id].to_s)
        core.discounts.apply_discount(request, deadline: core_deadline)
      end
    end

    private

    # nil when it is no gift card.
    def use_gift_card(order_id, code)
      return unless GIFT_CARD.match?(code)

      core_answer do
        request = V1::UseGiftCardRequest.new(order_id:, code:, buyer_id: context[:buyer_id].to_s)
        core.gift_cards.use_gift_card(request, deadline: core_deadline)
      rescue GRPC::NotFound
        return nil
      end.merge(gift_card: true)
    end

    def core_answer = { gift_card: false, **super }
    def failure(code, message) = { gift_card: false, **super }
  end
end
