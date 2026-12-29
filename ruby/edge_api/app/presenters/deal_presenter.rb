# frozen_string_literal: true

# A prepaid deal as the dashboard sees it: its terms and how it is doing.
module DealPresenter
  module_function

  # "$55 for $50", as the team's history names it.
  def label(deal)
    [deal.value, deal.price].map { "$#{format('%.2f', it.amount_minor / 100.0).delete_suffix('.00')}" }.join(" for ")
  end

  def call(deal)
    { "id" => deal.id, "currency" => deal.price.currency, "price" => deal.price.amount_minor, "value" => deal.value.amount_minor,
      "active" => deal.active, "created" => deal.created_at.seconds, "sold" => deal.sold,
      "taken" => BillingPresenter.money(deal.taken), "unspent" => BillingPresenter.money(deal.unspent) }
  end
end
