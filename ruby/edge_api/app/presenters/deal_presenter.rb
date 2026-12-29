# frozen_string_literal: true

# A prepaid deal as the dashboard sees it: its terms and how it is doing.
module DealPresenter
  module_function

  # "$55 for $50" or "Flat white, 10 for the price of 9", as the team's history names it.
  def label(deal)
    return "#{deal.item.name}, #{deal.item.pieces} for the price of #{deal.item.paid_pieces}" if deal.item

    [deal.value, deal.price].map { "$#{format('%.2f', it.amount_minor / 100.0).delete_suffix('.00')}" }.join(" for ")
  end

  def call(deal)
    { "id" => deal.id, "currency" => deal.price.currency, "price" => deal.price.amount_minor, "value" => deal.value.amount_minor,
      "item" => deal.item&.to_h&.transform_keys(&:to_s),
      "active" => deal.active, "created" => deal.created_at.seconds, "sold" => deal.sold,
      "taken" => BillingPresenter.money(deal.taken), "unspent" => BillingPresenter.money(deal.unspent) }
  end
end
