# frozen_string_literal: true

# The merchant-facing payment link resource.
module PaymentLinkPresenter
  module_function

  def call(link)
    {
      "id" => link.id,
      "object" => "payment_link",
      "url" => "#{ENV.fetch('PAYMENT_LINK_BASE_URL', 'http://localhost:3000/pay').chomp('/')}/#{link.code}",
      "active" => link.active,
      "title" => link.title,
      "description" => link.description,
      "pricing" => link.pricing.to_s.delete_prefix("PAYMENT_LINK_PRICING_").downcase,
      **price(link),
      "quantity" => (link.quantity if link.has_quantity?),
      "remaining" => (link.remaining if link.has_remaining?),
      "sales" => link.sales,
      "amount_collected" => link.collected&.amount_minor.to_i,
      "return_url" => link.return_url.presence,
      "created" => link.created_at&.seconds
    }
  end

  def price(link)
    {
      "amount" => link.amount&.amount_minor,
      "minimum" => link.minimum&.amount_minor,
      "suggested" => link.suggested&.amount_minor,
      "currency" => (link.amount || link.minimum).currency.downcase
    }
  end
end
