# frozen_string_literal: true

module App
  # Paying a shop out from the dashboard, for the merchant in JWallet-Merchant.
  # Moving money to the bank and choosing when it goes need payouts.manage
  # (owners and admins); anyone who sees the business may see what is possible.
  #
  #   GET  /app/payouts/options   what may go now, what it costs, what is in the way
  #   POST /app/payouts           pay out some or all of it, once per Idempotency-Key
  #   POST /app/payouts/schedule  when the regular payouts run
  #
  # These are for people only. An API key cannot send money to a bank.
  class PayoutsController < BaseController
    PERMISSION = "payouts.manage"
    VIEW = "business.view" # a cashier sees no balance
    METHODS = { "standard" => :PAYOUT_METHOD_STANDARD, "instant" => :PAYOUT_METHOD_INSTANT }.freeze

    before_action { allowed!(request.get? ? VIEW : PERMISSION) }

    def options
      found = payouts.get_payout_options(V1::GetPayoutOptionsRequest.new(merchant_id:, currency:), deadline:)
      render json: PayoutOptionsPresenter.call(found)
    end

    # amount: what leaves the balance, fee included. fee: what the person was
    # shown; if it is no longer right nothing is sent.
    def create
      wanted = V1::RequestPayoutRequest.new(idempotency:, merchant_id:, requested_by: user_id,
                                            fee_minor: integer(:fee), method: speed,
                                            amount: V1::Money.new(amount_minor: integer(:amount), currency:))
      payout = payouts.request_payout(wanted, deadline:).payout
      PayoutWorkflows.start(payout)
      record("create", payout.id)
      render json: PayoutPresenter.call(payout), status: :created
    end

    def schedule
      wanted = V1::PayoutSchedule.new(frequency: string_param(:frequency), weekday: integer(:weekday, default: 0),
                                      day_of_month: integer(:day_of_month, default: 0))
      saved = payouts.set_payout_schedule(V1::SetPayoutScheduleRequest.new(merchant_id:, schedule: wanted, updated_by: user_id),
                                          deadline:).schedule
      record("schedule", saved.frequency)
      render json: PayoutOptionsPresenter.schedule(saved)
    end

    private

    # Reads may use a recent answer about the member's role; a payout asks again.
    def access
      merchant = request.headers[::V1::BaseController::MERCHANT_HEADER].presence or
        raise api_error(400, "invalid_request_error", "merchant_missing", "Choose a business first.")
      @access ||= TeamSessions.resolve(session_token, merchant_id: merchant, fresh: !request.get?)
    end

    def merchant_id = access.merchant_id
    def payouts = CoreClient.payouts

    def allowed!(permission)
      return if access.allows?(permission)

      raise api_error(403, "permission_error", "permission_denied",
                      "Your role does not allow this. Ask an owner or admin of your team.")
    end

    # Pressing the button twice, or a retry after a lost answer, sends the
    # same key and gets the same payout.
    def idempotency
      key = request.headers[::V1::BaseController::IDEMPOTENCY_HEADER].to_s
      invalid!("Idempotency-Key is required") unless key.length.between?(1, ::V1::BaseController::MAX_IDEMPOTENCY_KEY)
      V1::IdempotencyContext.new(actor: "merchant:#{merchant_id}", key:)
    end

    def currency
      currency = string_param(:currency)
      return "USD" if currency.empty?

      currency.match?(/\A[a-zA-Z]{3}\z/) ? currency.upcase : invalid!("currency must be a three-letter code", :currency)
    end

    def speed
      METHODS.fetch(string_param(:method)) { invalid!("method must be standard or instant", :method) }
    end

    def integer(name, default: nil)
      value = params[name]
      return default if value.blank? && default

      number = Integer(value.to_s, 10, exception: false)
      number&.between?(0, 2**53) ? number : invalid!("#{name} must be a whole number", name)
    end

    def invalid!(message, param = nil)
      raise api_error(400, "invalid_request_error", "parameter_invalid", message, param: param&.to_s)
    end

    def record(action, target)
      DashboardActions.record(access, controller: controller_name, action:, target:)
    end
  end
end
