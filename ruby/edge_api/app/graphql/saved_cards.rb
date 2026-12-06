# frozen_string_literal: true

# Reads and resolves the signed-in buyer's saved cards through core.
module SavedCards
  V1 = Jwallet::Core::V1

  module_function

  def list(core, buyer_id:, deadline:)
    core.buyers.list_saved_payment_methods(V1::ListSavedPaymentMethodsRequest.new(buyer_id:), deadline:)
        .payment_methods.map { |card| to_h(card) }
  end

  # {stripe_payment_method_id, stripe_customer_id} of one of the buyer's own
  # cards, or nil. Another buyer's card id resolves to nil.
  def resolve(core, buyer_id:, id:, deadline:)
    response = core.buyers.get_saved_payment_method(V1::SavedPaymentMethodRef.new(buyer_id:, saved_payment_method_id: id),
                                                    deadline:)
    { stripe_payment_method_id: response.payment_method.stripe_payment_method_id,
      stripe_customer_id: response.stripe_customer_id }
  rescue GRPC::NotFound, GRPC::InvalidArgument
    nil
  end

  def to_h(card)
    { id: card.id, brand: card.brand, last4: card.last4, exp_month: card.exp_month, exp_year: card.exp_year,
      is_default: card.is_default, stripe_payment_method_id: card.stripe_payment_method_id }
  end
end
