# frozen_string_literal: true

module App
  # /app/organisations/:organisation_id/discounts: a shop's discount codes.
  # merchant_id picks which of the organisation's merchants, as on the billing page.
  #
  #   GET   codes with their results, those that work first
  #   POST  make one: code, kind (percent or amount), currency, percent_bps or
  #         amount, min_spend, max_uses, once_per_customer, expires_at (unix)
  #   POST  :id/stop  nobody can use it from then on
  class DiscountsController < BaseController
    LATEST = Time.utc(2200).to_i

    before_action { @organisation = request.get? ? require_membership! : require_permission!("account.manage") }

    def index
      found = CoreClient.discounts.list_discounts(V1::ListDiscountsRequest.new(merchant_id:), deadline:)
      render json: list(found.discounts.map { DiscountPresenter.call(it) })
    end

    def create
      made = CoreClient.discounts.create_discount(
        V1::CreateDiscountRequest.new(idempotency:, merchant_id:, discount: V1::Discount.new(**terms)), deadline:
      )
      record("discount.created", target: made.code)
      render json: DiscountPresenter.call(made), status: :created
    end

    def stop
      stopped = CoreClient.discounts.stop_discount(V1::StopDiscountRequest.new(merchant_id:, id: params[:id].to_s), deadline:)
      record("discount.stopped", target: stopped.code)
      render json: DiscountPresenter.call(stopped)
    end

    private

    def merchant_id = merchant_of(@organisation)
    def idempotency = V1::IdempotencyContext.new(actor: "user:#{user_id}", key: request.headers["Idempotency-Key"].to_s)

    def terms
      expires = number(:expires_at, most: LATEST)
      { code: string_param(:code), kind: string_param(:kind).upcase, currency: string_param(:currency).upcase,
        percent_bps: number(:percent_bps), amount_minor: number(:amount), min_spend_minor: number(:min_spend),
        max_uses: number(:max_uses), once_per_customer: ActiveModel::Type::Boolean.new.cast(params[:once_per_customer]) || false,
        expires_at: expires.zero? ? nil : Google::Protobuf::Timestamp.new(seconds: expires) }
    end
  end
end
