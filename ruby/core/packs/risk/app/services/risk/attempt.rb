# frozen_string_literal: true

module Risk
  # What somebody is trying to do, as far as a check is concerned.
  Attempt = Data.define(:id, :operation, :amount, :currency, :buyer_id, :merchant_id, :counterparty_id, :order_id, :card_key,
                        :address_key, :device_key, :sale_id, :at, :through_api) do
    def self.build(**given) = new(**members.to_h { [it, nil] }, amount: 0, currency: "USD", through_api: false, **given)

    def payment? = PAYMENTS.include?(operation)
    def by_card? = operation == "card_payment"
    # Paying by card without an account, on our own pages.
    def guest? = by_card? && buyer_id.nil? && !through_api

    # Paying a sale staff rang up at the till, on the customer's own phone.
    def at_counter? = !sale_id.nil?

    # Its columns in risk.assessments.
    def kept = to_h.except(:at, :through_api).merge(created_at: at)

    # What a review of it covers, and an approval lets through.
    def subject
      case operation
      when "transfer" then "transfer:#{buyer_id}:#{counterparty_id}"
      when "top_up" then "top_up:#{buyer_id}"
      when "payout" then "payout:#{merchant_id}"
      else "payment:#{order_id}"
      end
    end
  end
end
