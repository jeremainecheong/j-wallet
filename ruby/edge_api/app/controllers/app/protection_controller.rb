# frozen_string_literal: true

module App
  # /app/organisations/:organisation_id/protection: how we look after a shop's
  # payments. merchant_id picks which of the organisation's merchants, as on
  # the billing page.
  #
  #   GET  its settings, and what was stopped or is being checked
  #   PUT  strictness (relaxed, standard or strict), guest_limit (minor units,
  #        empty for none)
  class ProtectionController < BaseController
    before_action { @organisation = request.get? ? require_membership! : require_permission!("account.manage") }

    def show = answer(CoreClient.risk.get_shop_protection(V1::GetShopProtectionRequest.new(merchant_id:), deadline:))

    def update
      request = V1::UpdateShopProtectionRequest.new(merchant_id:, strictness: string_param(:strictness).upcase,
                                                    guest_limit: number(:guest_limit), actor: "user:#{user_id}")
      saved = CoreClient.risk.update_shop_protection(request, deadline:)
      record("protection.changed", target: saved.strictness.downcase)
      answer(saved)
    end

    private

    def merchant_id = merchant_of(@organisation)

    def answer(seen)
      render json: {
        strictness: seen.strictness.downcase, guest_limit: seen.guest_limit.nonzero?, checked: seen.checked,
        stopped: seen.stopped, stopped_amount: seen.stopped_amount.amount_minor, checking: seen.checking,
        checking_amount: seen.checking_amount.amount_minor, currency: seen.checking_amount.currency,
        payments: seen.payments.map { payment(it) }
      }
    end

    def payment(row)
      { order_id: row.order_id, amount: row.amount.amount_minor, currency: row.amount.currency, status: row.status.downcase,
        reasons: row.reasons.to_a, created_at: row.created_at_unix }
    end
  end
end
