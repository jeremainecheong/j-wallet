# frozen_string_literal: true

module App
  # /app/organisations/:organisation_id/billing: what the organisation pays
  # J-Wallet. merchant_id picks whose rates and places taken to show: by default
  # the live merchant's, or the test one's until live payments open. Plan,
  # usage and invoices are the organisation's.
  #
  #   GET            plan, rates, usage this period, limits, card, and the plans on sale
  #   GET  invoices  newest first
  #   POST plan      move to a plan; answers with a page to pay on when there
  #                  is no subscription yet
  #   POST portal    a page to change the card and see invoices
  #   POST sync      read the subscription again after either page
  class BillingController < BaseController
    # Error type of the workflow -> HTTP status, type and code.
    REFUSALS = { "StripeCardError" => [402, "card_error", "card_declined"],
                 "CoreInvalidArgument" => [400, "invalid_request_error", "parameter_invalid"],
                 "CoreNotFound" => [404, "invalid_request_error", "resource_missing"],
                 "CoreFailedPrecondition" => [409, "invalid_request_error", "billing_state_conflict"] }.freeze

    rescue_from BillingWorkflows::Refused do |e|
      status, type, code = REFUSALS[e.type]
      next render_error(status, type, code, e.message) if status

      Rails.logger.error("billing workflow refused: #{e.type}: #{e.message}")
      render_error(502, "api_error", "billing_unavailable", "Billing is not available right now. Try again later.")
    end
    rescue_from BillingWorkflows::Busy do |e|
      render_error(409, "invalid_request_error", "billing_change_in_progress", e.message)
    end
    rescue_from BillingWorkflows::StillWorking do |e|
      render_error(503, "api_error", "service_unavailable", e.message)
    end
    rescue_from Temporalio::Error::RPCError do |e|
      Rails.logger.error("temporal call failed: #{e.class}: #{e.message}")
      render_error(503, "api_error", "service_unavailable", "Billing is not available right now. Try again in a moment.")
    end

    before_action { @organisation = request.get? ? require_membership! : require_permission!("billing.manage") }

    def show
      plans = CoreClient.billing.list_plans(V1::ListPlansRequest.new, deadline:).plans
      render json: { **BillingPresenter.call(billing), "plans" => plans.map { BillingPresenter.plan(it) } }
    end

    def invoices
      found = CoreClient.billing.list_billing_invoices(V1::ListBillingInvoicesRequest.new(merchant_id:, limit: 24), deadline:)
      render json: list(found.invoices.map { BillingPresenter.invoice(it) })
    end

    def plan
      code = string_param(:plan)
      raise api_error(400, "invalid_request_error", "parameter_missing", "plan is required", param: "plan") if code.empty?

      result = BillingWorkflows.change_plan(account_id:, plan: code, return_url:)
      record("billing.plan_requested", target: code)
      return render json: { url: result["url"] } if result["status"] == "redirect"

      show
    end

    def portal
      url = BillingWorkflows.portal(account_id:, return_url:)
      return render json: { url: } if url

      raise api_error(409, "invalid_request_error", "billing_state_conflict", "Choose a paid plan first.")
    end

    def sync
      BillingWorkflows.sync(account_id)
      show
    end

    private

    def billing = CoreClient.billing.get_billing(V1::GetBillingRequest.new(merchant_id:), deadline:)

    def account_id = @account_id ||= billing.account_id

    def merchant_id
      own = [@organisation.test_merchant_id, @organisation.live_merchant_id].compact_blank
      asked = string_param(:merchant_id).presence || (@organisation.live_open ? own.last : own.first)
      return asked if own.include?(asked)

      raise api_error(404, "invalid_request_error", "resource_missing", "merchant not found", param: "merchant_id")
    end

    def return_url
      url = string_param(:return_url)
      return url if url.match?(%r{\Ahttps?://[^\s?#]+\z})

      raise api_error(400, "invalid_request_error", "parameter_invalid", "return_url must be an http(s) URL without a query",
                      param: "return_url")
    end

    # The change has gone through, so a failure to note it only gets logged.
    def record(action, target:)
      accounts.record_audit_event(V1::RecordAuditEventRequest.new(actor:, action:, target:, detail_json: "{}"), deadline:)
    rescue GRPC::BadStatus => e
      Rails.logger.error("billing action not recorded: #{action} user=#{user_id} #{e.class}")
    end
  end
end
