# frozen_string_literal: true

module Mutations
  # What to tell a buyer when core will not take a payment for an order. The
  # mutation supplies failure(code, message, order).
  module OrderRefusals
    # Core's words say what the buyer can do about it.
    SAFETY = { "payment_blocked" => :STOPPED, "sign_in_to_pay" => :SIGN_IN_TO_PAY, "check_unavailable" => :TRY_LATER }.freeze

    private

    # core names the product when an order has several.
    def sold_out(details)
      name = details[/\A(?!payment link )(.+) is sold out\z/, 1]
      "#{name ? "#{name} just sold out" : 'Someone else just got the last one'}. You were not charged."
    end

    def core_refusal(error, order)
      case error
      when GRPC::FailedPrecondition then refused(error, order)
      when GRPC::NotFound then failure(:NOT_FOUND, "Order not found")
      when GRPC::InvalidArgument then failure(:INVALID, error.details, order)
      when GRPC::Aborted, GRPC::Unavailable, GRPC::DeadlineExceeded
        failure(:RETRY, "We could not confirm the payment. Try again; you will not be charged twice.", order)
      else raise error
      end
    end

    def refused(error, order)
      code = error.metadata.to_h["error-code"]
      safety = SAFETY[code]
      return failure(safety, error.details, order) if safety

      if error.details.include?("insufficient funds")
        failure(:INSUFFICIENT_FUNDS, "Your J-Wallet balance does not cover this order", order)
      elsif code == "reward_changed"
        failure(:REWARD_CHANGED, "Your reward has changed since you opened this page. Nothing was charged.", order)
      elsif code == "price_changed"
        failure(:PRICE_CHANGED, "The price has changed since you opened this page. Nothing was charged.", current_order(order))
      elsif code == "discount_gone"
        failure(:CODE_GONE, "The discount code no longer works, so this is the full price. Nothing was charged.",
                without_code(order))
      elsif code == "prepaid_gone"
        failure(:PREPAID_CHANGED, "Part of what you paid ahead has just been spent. Nothing was charged.",
                with_prepaid(order, true))
      elsif code == "sold_out"
        failure(:SOLD_OUT, sold_out(error.details), order)
      else
        failure(:NOT_PAYABLE, "This order can no longer be paid", current_order(order))
      end
    end

    def with_prepaid(order, use)
      Checkout.use_prepaid(core, order, buyer_id: context[:buyer_id], use:, deadline: core_deadline)
    rescue GRPC::BadStatus
      order
    end

    def current_order(order) = Checkout.find_order(core, order.id, deadline: core_deadline) || order

    # Takes off a code that stopped working, so the buyer can pay the full price.
    def without_code(order)
      core.discounts.remove_discount(Jwallet::Core::V1::RemoveDiscountRequest.new(order_id: order.id),
                                     deadline: core_deadline).order
    rescue GRPC::BadStatus
      current_order(order)
    end
  end
end
