# frozen_string_literal: true

# What a shop sells ahead, beside a payment or after it.
module ShopDeals
  module_function

  # nil when it sells nothing. An extra on the page: when core cannot say, checkout goes on without it.
  def find(core, shop, currency:, deadline:)
    found = core.deals.list_shop_deals(Jwallet::Core::V1::ListShopDealsRequest.new(**shop, currency:), deadline:)
    found unless found.deals.empty?
  rescue GRPC::BadStatus => e
    Rails.logger.warn("deals left out: #{e.class}") unless e.is_a?(GRPC::NotFound) || e.is_a?(GRPC::InvalidArgument)
    nil
  end
end
