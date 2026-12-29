# frozen_string_literal: true

module App
  # /app/organisations/:organisation_id/deals: the prepaid deals a shop sells.
  # merchant_id picks which of the organisation's merchants, as on the billing page.
  #
  #   GET   deals with their results, those on offer first
  #   POST  make one: currency, price (what customers pay), value (what they get)
  #         item, pieces, paid_pieces: the same put in things, 10 flat whites for the price of 9
  #   POST  :id/stop  nobody can buy it from then on
  class DealsController < BaseController
    before_action { @organisation = require_permission!(request.get? ? "business.view" : "account.manage") }

    def index
      found = CoreClient.deals.list_deals(V1::ListDealsRequest.new(merchant_id:), deadline:)
      render json: list(found.deals.map { DealPresenter.call(it) })
    end

    def create
      request = V1::CreateDealRequest.new(idempotency:, merchant_id:, price: money(:price), value: money(:value), item:)
      made = CoreClient.deals.create_deal(request, deadline:)
      record("deal.created", target: DealPresenter.label(made))
      render json: DealPresenter.call(made), status: :created
    end

    def stop
      stopped = CoreClient.deals.stop_deal(V1::StopDealRequest.new(merchant_id:, id: params[:id].to_s), deadline:)
      record("deal.stopped", target: DealPresenter.label(stopped))
      render json: DealPresenter.call(stopped)
    end

    private

    def merchant_id = merchant_of(@organisation)
    def idempotency = V1::IdempotencyContext.new(actor: "user:#{user_id}", key: request.headers["Idempotency-Key"].to_s)

    def item
      name = string_param(:item)
      V1::DealItem.new(name:, pieces: number(:pieces, most: 99), paid_pieces: number(:paid_pieces, most: 99)) if name.present?
    end

    def money(name) = V1::Money.new(amount_minor: number(name), currency: string_param(:currency).upcase)
  end
end
