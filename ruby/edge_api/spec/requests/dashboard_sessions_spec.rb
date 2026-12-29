# frozen_string_literal: true

RSpec.describe "Dashboard sessions on the merchant API", type: :request do
  def create_order = post("/v1/orders", params: { amount: 100, currency: "usd" }, headers: session_headers)

  before do
    allow(orders_stub).to receive_messages(list_orders: PB::ListOrdersResponse.new,
                                           create_order: PB::CreateOrderResponse.new(order: grpc_order))
  end

  it "lets a viewer look but not touch" do
    sign_in_as(:viewer)
    get "/v1/orders", headers: session_headers
    expect(response).to have_http_status(:ok)
    create_order
    expect(response).to have_http_status(:forbidden)
    expect(json["error"]).to include("type" => "permission_error", "code" => "permission_denied")
    expect(orders_stub).not_to have_received(:create_order)
  end

  it "shows a cashier nothing of the business" do
    sign_in_as(:cashier)
    %w[orders balance payouts payment_links disputes account webhook_endpoints].each do |page|
      get "/v1/#{page}", headers: session_headers
      expect(response).to have_http_status(:forbidden), page
    end
    member_of_organisation(:cashier, permissions: %w[till.sell])
    get "/app/organisations/#{organisation_id}/billing", headers: session_headers
    expect(response).to have_http_status(:forbidden)
  end

  it "holds each write to its own permission" do
    sign_in_as(:support)
    create_order
    expect(response).to have_http_status(:ok)
    post "/v1/webhook_endpoints", params: { url: "https://example.com" }, headers: session_headers
    expect(response).to have_http_status(:forbidden)
    post "/v1/account/onboarding_link", headers: session_headers
    expect(response).to have_http_status(:forbidden)
  end

  it "records who made a change, and still answers when that fails" do
    sign_in_as(:owner)
    create_order
    expect(accounts_stub).to have_received(:record_audit_event)
      .with(have_attributes(action: "order.created", target: grpc_order.id, actor: have_attributes(organisation_id:)), anything)

    allow(accounts_stub).to receive(:record_audit_event).and_raise(GRPC::Unavailable)
    create_order
    expect(response).to have_http_status(:ok)
  end

  it "reuses an answer for reads but asks again before every write" do
    sign_in_as(:owner)
    3.times { get "/v1/orders", headers: session_headers }
    expect(accounts_stub).to have_received(:authenticate_session).once
    allow(accounts_stub).to receive(:authenticate_session)
      .and_raise(grpc_error(GRPC::Unauthenticated, "sign in again", "session_invalid"))
    create_order
    expect(response).to have_http_status(:unauthorized)
    expect(orders_stub).not_to have_received(:create_order)
  end

  it "needs to be told which merchant" do
    sign_in_as(:owner)
    get "/v1/orders", headers: { "Authorization" => "Bearer #{session_token}" }
    expect(json.dig("error", "code")).to eq("merchant_missing")
  end
end
