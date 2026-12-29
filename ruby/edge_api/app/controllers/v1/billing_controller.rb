# frozen_string_literal: true

module V1
  # What the merchant pays J-Wallet. The billing account belongs to the
  # merchant's organisation, so its test and live merchants show the same one.
  #
  #   GET  /v1/billing           plan, rates, usage this period, limits, card
  #   GET  /v1/billing/invoices  newest first
  #   POST /v1/billing/plan      move to a plan; answers with a page to pay on
  #                              when there is no subscription yet
  #   POST /v1/billing/portal    a page to change the card and see invoices
  #   POST /v1/billing/sync      read the subscription again after either page
  class BillingController < BaseController
    self.write_permission = "billing.manage"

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

    def show = render_resource(BillingPresenter.call(billing))

    def invoices
      limit = integer_param(:limit, required: false) || 12
      raise api_error(400, "invalid_request_error", "parameter_invalid", "limit must be 1 to 100", param: "limit") unless
        limit.between?(1, 100)

      found = CoreClient.billing.list_billing_invoices(V1::ListBillingInvoicesRequest.new(merchant_id:, limit:),
                                                       deadline: CoreClient.deadline).invoices
      render json: { "object" => "list", "data" => found.map { versioned(BillingPresenter.invoice(it)) }, "has_more" => false }
    end

    def plan
      raise api_error(400, "invalid_request_error", "parameter_missing", "plan is required", param: "plan") if
        params[:plan].blank?

      result = BillingWorkflows.change_plan(account_id:, plan: params[:plan].to_s, return_url:)
      return render_resource({ "object" => "billing_redirect", "url" => result["url"] }) if result["status"] == "redirect"

      show
    end

    def portal
      url = BillingWorkflows.portal(account_id:, return_url:)
      return render_resource({ "object" => "billing_redirect", "url" => url }) if url

      raise api_error(409, "invalid_request_error", "billing_state_conflict", "Choose a paid plan first.")
    end

    def sync
      BillingWorkflows.sync(account_id)
      show
    end

    private

    def billing
      CoreClient.billing.get_billing(V1::GetBillingRequest.new(merchant_id:), deadline: CoreClient.deadline)
    end

    def account_id = billing.account_id

    def return_url
      url = params[:return_url].to_s
      return url if url.match?(%r{\Ahttps?://[^\s?#]+\z})

      raise api_error(400, "invalid_request_error", "parameter_invalid", "return_url must be an http(s) URL without a query",
                      param: "return_url")
    end
  end
end
