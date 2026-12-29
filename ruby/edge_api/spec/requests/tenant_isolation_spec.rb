# frozen_string_literal: true

# Core as merchant A sees it when it asks for something of merchant B's.
# Lookups by bare id answer with B's object, so edge_api must notice; calls
# that name a merchant must name A, and find nothing. Any other call would
# act on B's data, so it is reported as a leak.
class OtherTenantCore
  B = "99999999-9999-4999-8999-999999999999"
  FOUND = {
    get_order: PB::GetOrderResponse.new(
      order: PB::Order.new(id: "x", merchant_id: B, payment_id: "p", status: :ORDER_STATUS_COMPLETED,
                           amount: PB::Money.new(amount_minor: 1, currency: "USD"))
    ),
    get_refund: PB::GetRefundResponse.new(refund: PB::Refund.new(id: "x", merchant_id: B)),
    explain_payout: PB::ExplainPayoutResponse.new(payout: PB::Payout.new(id: "x", merchant_id: B)),
    list_payout_transactions: PB::ListPayoutTransactionsResponse.new(payout: PB::Payout.new(id: "x", merchant_id: B)),
    get_dispute: PB::GetDisputeResponse.new(dispute: PB::Dispute.new(id: "x", merchant_id: B, status: "NEEDS_RESPONSE"))
  }.freeze

  attr_reader :leaks, :calls

  def initialize(caller_id)
    @caller_id = caller_id
    @leaks = []
    @calls = 0
  end

  def method_missing(name, request, **)
    @calls += 1
    return FOUND.fetch(name) if FOUND.key?(name)

    @leaks << name unless request.respond_to?(:merchant_id) && request.merchant_id == @caller_id
    raise GRPC::NotFound.new("not found", { "error-code" => "resource_missing" })
  end

  def respond_to_missing?(...) = true
end

RSpec.describe "Tenant isolation", :off_contract, type: :request do # its core refuses calls that never fail for real
  credentials = { "an API key" => :auth_headers, "a dashboard session" => :session_headers }

  let(:core) { OtherTenantCore.new(merchant_id) }
  # Enough to get every write past its own validation.
  let(:params) do
    { amount: 100, currency: "usd", payment_method: "pm_card_visa", reason: "x", title: "x", url: "https://example.com/hook",
      event_id: "e", legal_name: "A", support_email: "a@example.com", submit: true, name: "x", price: 1, tips: true,
      image: "eA==",
      stage: "ready", minutes: 5, from: 1, to: 2, method: "cash", due_days: 14, remind: true,
      lines: [{ name: "x", price: 100, quantity: 1 }], evidence: { product_description: "x" } }
  end

  before do
    sign_in_as(:owner)
    stubs = %i[orders card_payments webhooks refunds funds payouts funding disputes onboarding wallet buyers
               identity payment_links till store staff subscriptions invoices]
    CoreClient.stub!(**stubs.to_h { [it, core] })
    [PaymentWorkflows, RefundWorkflows, DisputeWorkflows].each do |workflows|
      workflows.singleton_methods(false).each do |name|
        allow(workflows).to receive(name).and_raise("#{workflows}.#{name} ran for another merchant")
      end
    end
  end

  # Every route but the catch-all 404, so a new endpoint is covered the day it is added.
  Rails.application.routes.routes.each do |route|
    next unless route.path.spec.to_s.start_with?("/v1/", "/till", "/invoicing") && route.verb.present?

    describe "#{route.verb} #{route.path.spec}" do
      let(:path) { route.path.spec.to_s.delete_suffix("(.:format)").gsub(/:\w+/, "77777777-7777-4777-8777-777777777777") }

      own = route.path.spec.to_s.start_with?("/till", "/invoicing") ? credentials.except("an API key") : credentials
      own.each do |credential, headers|
        it "never reaches another merchant's data with #{credential}" do
          public_send(route.verb.downcase, path, params:, headers: public_send(headers))
          expect(core.leaks).to be_empty
          expect(core.calls).to be_positive
          expect(response).to have_http_status(:not_found)
          expect(json.dig("error", "code")).to eq("resource_missing")
        end
      end
    end
  end

  it "refuses a session for a merchant outside the user's organisations" do
    get "/v1/orders", headers: session_headers("JWallet-Merchant" => OtherTenantCore::B)
    expect(response).to have_http_status(:not_found)
    expect(core.calls).to be_zero
  end
end
