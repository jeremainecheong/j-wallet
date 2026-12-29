# frozen_string_literal: true

module Types
  # Whose deals: the shop itself, or whatever of its the buyer is about to pay.
  class DealShopInput < BaseInputObject
    graphql_name "DealShop"
    one_of

    argument :merchant_id, ID, required: false
    argument :order_id, ID, required: false
    argument :payment_link_code, String, required: false
    argument :till_sale_code, String, required: false
  end
end
