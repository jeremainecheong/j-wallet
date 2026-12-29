# frozen_string_literal: true

RSpec.describe "Dashboard discounts", type: :request do
  let(:discounts_stub) { instance_double(PB::DiscountsService::Stub) }
  let(:base) { "/app/organisations/#{organisation_id}/discounts" }
  let(:discount) do
    PB::Discount.new(id: "d-1", code: "SPRING20", kind: "PERCENT", currency: "USD", percent_bps: 2_000, max_uses: 100,
                     created_at: Google::Protobuf::Timestamp.new(seconds: 1_798_500_000), uses: 12, active: true,
                     sales: PB::Money.new(amount_minor: 9_600, currency: "USD"),
                     given: PB::Money.new(amount_minor: 2_400, currency: "USD"))
  end

  before do
    CoreClient.stub!(discounts: discounts_stub)
    allow(discounts_stub).to receive_messages(list_discounts: PB::ListDiscountsResponse.new(discounts: [discount]),
                                              create_discount: discount, stop_discount: discount)
    sign_in_as(:owner)
    member_of_organisation(:owner, permissions: %w[account.manage])
  end

  it "lists codes with what they sold" do
    get base, headers: session_headers
    expect(json["data"].first).to include("code" => "SPRING20", "kind" => "percent", "percent_bps" => 2_000, "amount" => nil,
                                          "max_uses" => 100, "expires_at" => nil, "uses" => 12,
                                          "given" => { "amount_minor" => 2_400, "currency" => "USD" })
    expect(discounts_stub).to have_received(:list_discounts).with(PB::ListDiscountsRequest.new(merchant_id:), any_args)
  end

  it "makes a code once per key and stops it, and notes who did" do
    params = { code: "spring20", kind: "percent", currency: "usd", percent_bps: 2_000, max_uses: 100, once_per_customer: true,
               expires_at: 1_800_000_000 }
    post base, params:, headers: session_headers.merge("Idempotency-Key" => "k-1")
    expect(response).to have_http_status(:created)
    expect(discounts_stub).to have_received(:create_discount) do |request, **|
      expect(request.idempotency).to have_attributes(actor: start_with("user:"), key: "k-1")
      expect(request.discount).to have_attributes(code: "spring20", kind: "PERCENT", currency: "USD", percent_bps: 2_000,
                                                  amount_minor: 0, max_uses: 100, once_per_customer: true)
      expect(request.discount.expires_at.seconds).to eq(1_800_000_000)
    end
    post "#{base}/d-1/stop", headers: session_headers
    %w[discount.created discount.stopped].each do |action|
      expect(accounts_stub).to have_received(:record_audit_event).with(have_attributes(action:, target: "SPRING20"), any_args)
    end
  end

  it "needs a role that may change the account, and numbers that are numbers" do
    post base, params: { code: "X", percent_bps: "a lot" }, headers: session_headers
    expect(response).to have_http_status(:bad_request)
    member_of_organisation(:cashier, permissions: %w[till.sell])
    post base, params: { code: "SPRING20" }, headers: session_headers
    expect(response).to have_http_status(:forbidden)
  end
end
