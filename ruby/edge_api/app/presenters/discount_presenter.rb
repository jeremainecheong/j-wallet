# frozen_string_literal: true

# A discount code as the dashboard sees it: its terms and how it is doing.
module DiscountPresenter
  module_function

  def call(discount)
    { "id" => discount.id, "code" => discount.code, "kind" => discount.kind.downcase, "currency" => discount.currency,
      "percent_bps" => discount.percent_bps.nonzero?, "amount" => discount.amount_minor.nonzero?,
      "min_spend" => discount.min_spend_minor, "max_uses" => discount.max_uses.nonzero?,
      "once_per_customer" => discount.once_per_customer, "active" => discount.active,
      "expires_at" => discount.expires_at&.seconds, "created" => discount.created_at.seconds, "uses" => discount.uses,
      "sales" => BillingPresenter.money(discount.sales), "given" => BillingPresenter.money(discount.given) }
  end
end
