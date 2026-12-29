# frozen_string_literal: true

module App
  # /app/organisations/:organisation_id/gift_cards: the gift cards a shop sells.
  # merchant_id picks which of the organisation's merchants, as on the billing page.
  #
  #   GET  whether it sells them, the code of the page that does, and the cards it sold
  #   PUT  enabled: start or stop selling. Cards already sold go on working.
  class GiftCardsController < BaseController
    before_action { @organisation = require_permission!(request.get? ? "business.view" : "account.manage") }

    def show
      shop = CoreClient.gift_cards.get_gift_shop(V1::GetGiftShopRequest.new(merchant_id:), deadline:)
      found = CoreClient.gift_cards.get_gift_results(V1::GetGiftResultsRequest.new(merchant_id:), deadline:)
      totals = { "taken" => found.taken, "unspent" => found.unspent }.transform_values { BillingPresenter.money(it) }
      render json: { **settings(shop), "sold" => found.sold, **totals, "cards" => found.cards.map { card(it) } }
    end

    def update
      enabled = ActiveModel::Type::Boolean.new.cast(params[:enabled])
      shop = CoreClient.gift_cards.set_gift_shop(V1::SetGiftShopRequest.new(merchant_id:, enabled: enabled == true), deadline:)
      record(shop.enabled ? "gift_cards.on" : "gift_cards.off")
      render json: settings(shop)
    end

    private

    def merchant_id = merchant_of(@organisation)
    def settings(shop) = { "enabled" => shop.enabled, "code" => shop.code.presence, "currency" => shop.currency }

    def card(sold)
      { "order_id" => sold.order_id, "last4" => sold.last4, "value" => sold.value.amount_minor, "left" => sold.left_minor,
        "status" => sold.status, "claimed" => sold.claimed, "created" => sold.created_at.seconds }
    end
  end
end
