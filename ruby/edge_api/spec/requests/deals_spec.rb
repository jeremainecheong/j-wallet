# frozen_string_literal: true

RSpec.describe "Dashboard deals", type: :request do
  let(:deals_stub) { instance_double(PB::DealsService::Stub) }
  let(:base) { "/app/organisations/#{organisation_id}/deals" }
  let(:deal) do
    PB::Deal.new(id: "d-1", merchant_id:, price: usd(5_000), value: usd(5_500), active: true, sold: 3, taken: usd(15_000),
                 unspent: usd(9_120), created_at: Google::Protobuf::Timestamp.new(seconds: 1_798_500_000))
  end

  def usd(amount_minor) = PB::Money.new(amount_minor:, currency: "USD")

  before do
    CoreClient.stub!(deals: deals_stub)
    allow(deals_stub).to receive_messages(create_deal: deal, stop_deal: deal,
                                          list_deals: PB::ListDealsResponse.new(deals: [deal]))
    sign_in_as(:owner)
    member_of_organisation(:owner, permissions: %w[account.manage business.view])
  end

  it "lists deals with what they brought in" do
    get base, headers: session_headers
    expect(json["data"].first).to include("price" => 5_000, "value" => 5_500, "active" => true, "sold" => 3,
                                          "unspent" => { "amount_minor" => 9_120, "currency" => "USD" })
    expect(deals_stub).to have_received(:list_deals).with(PB::ListDealsRequest.new(merchant_id:), any_args)
  end

  it "makes a deal once per key and stops it, and notes who did" do
    post base, params: { currency: "usd", price: 5_000, value: 5_500 }, headers: session_headers.merge("Idempotency-Key" => "k-1")
    expect(response).to have_http_status(:created)
    expect(deals_stub).to have_received(:create_deal) do |request, **|
      expect(request.idempotency).to have_attributes(actor: start_with("user:"), key: "k-1")
      expect(request).to have_attributes(merchant_id:, price: usd(5_000), value: usd(5_500))
    end
    post "#{base}/d-1/stop", headers: session_headers
    %w[deal.created deal.stopped].each do |action|
      expect(accounts_stub).to have_received(:record_audit_event).with(have_attributes(action:, target: "$55 for $50"), any_args)
    end
  end

  it "makes one put in things" do
    deal.item = PB::DealItem.new(name: "Flat white", pieces: 10, paid_pieces: 9)
    post base, params: { currency: "usd", price: 4_500, value: 5_000, item: "Flat white", pieces: 10, paid_pieces: 9 },
               headers: session_headers
    expect(deals_stub).to have_received(:create_deal).with(having_attributes(item: deal.item), any_args)
    expect(json["item"]).to eq("name" => "Flat white", "pieces" => 10, "paid_pieces" => 9)
    noted = have_attributes(target: "Flat white, 10 for the price of 9")
    expect(accounts_stub).to have_received(:record_audit_event).with(noted, any_args)
  end

  it "is closed to people who only work the till" do
    member_of_organisation(:cashier, permissions: %w[till.sell])
    get base, headers: session_headers
    expect(response).to have_http_status(:forbidden)
    post base, params: { currency: "usd", price: 5_000, value: 5_500 }, headers: session_headers
    expect(response).to have_http_status(:forbidden)
  end
end
