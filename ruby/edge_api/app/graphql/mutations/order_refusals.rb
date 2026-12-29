# frozen_string_literal: true

module Mutations
  # What to tell a buyer when core will not take a payment for an order. The
  # mutation supplies failure(code, message, order).
  module OrderRefusals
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
      if error.details.include?("insufficient funds")
        failure(:INSUFFICIENT_FUNDS, "Your J-Wallet balance does not cover this order", order)
      elsif error.metadata.to_h["error-code"] == "reward_changed"
        failure(:REWARD_CHANGED, "Your reward has changed since you opened this page. Nothing was charged.", order)
      elsif error.metadata.to_h["error-code"] == "sold_out"
        failure(:SOLD_OUT, sold_out(error.details), order)
      else
        current = Checkout.find_order(core, order.id, deadline: core_deadline) || order
        failure(:NOT_PAYABLE, "This order can no longer be paid", current)
      end
    end
  end
end
