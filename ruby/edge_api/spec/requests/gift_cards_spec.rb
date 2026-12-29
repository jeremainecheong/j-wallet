# frozen_string_literal: true

RSpec.describe "Dashboard gift cards", type: :request do
  let(:gift_cards_stub) { instance_double(PB::GiftCardsService::Stub) }
  let(:base) { "/app/organisations/#{organisation_id}/gift_cards" }
  let(:shop) { PB::GiftShop.new(enabled: true, code: "abc", currency: "USD") }
  let(:results) do
    card = PB::SoldGiftCard.new(order_id: "o-1", last4: "x7k2", value: usd(5_000), left_minor: 3_800, status: "ACTIVE",
                                claimed: true, created_at: Google::Protobuf::Timestamp.new(seconds: 1_798_500_000))
    PB::GetGiftResultsResponse.new(cards: [card], sold: 1, taken: usd(5_000), unspent: usd(3_800))
  end

  def usd(amount_minor) = PB::Money.new(amount_minor:, currency: "USD")

  before do
    CoreClient.stub!(gift_cards: gift_cards_stub)
    allow(gift_cards_stub).to receive_messages(get_gift_shop: shop, set_gift_shop: shop, get_gift_results: results)
    sign_in_as(:owner)
    member_of_organisation(:owner, permissions: %w[account.manage business.view])
  end

  it "shows what was sold and is still owed" do
    get base, headers: session_headers
    expect(json).to include("enabled" => true, "code" => "abc", "sold" => 1,
                            "unspent" => { "amount_minor" => 3_800, "currency" => "USD" })
    expect(json["cards"]).to eq([{ "order_id" => "o-1", "last4" => "x7k2", "value" => 5_000, "left" => 3_800,
                                   "status" => "ACTIVE", "claimed" => true, "created" => 1_798_500_000 }])
  end

  it "switches them on for whoever runs the business" do
    put base, params: { enabled: true }, headers: session_headers
    expect(response).to have_http_status(:ok)
    expect(gift_cards_stub).to have_received(:set_gift_shop).with(PB::SetGiftShopRequest.new(merchant_id:, enabled: true),
                                                                  any_args)
    member_of_organisation(:owner, permissions: %w[business.view])
    put base, params: { enabled: false }, headers: session_headers
    expect(response).to have_http_status(:forbidden)
  end
end
