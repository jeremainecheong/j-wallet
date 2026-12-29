# frozen_string_literal: true

RSpec.describe "A shop's protection", type: :request do
  let(:risk) { instance_double(PB::RiskService::Stub) }
  let(:path) { "/app/organisations/#{organisation_id}/protection" }
  let(:usd) { ->(amount) { PB::Money.new(amount_minor: amount, currency: "USD") } }
  let(:seen) do
    payment = PB::ProtectedPayment.new(order_id: "o-1", amount: usd[120_00], status: "CHECKING", reasons: ["A large amount"],
                                       created_at_unix: 1_800_000_000)
    PB::ShopProtection.new(strictness: "STANDARD", guest_limit: 0, checked: 40, stopped: 2, stopped_amount: usd[90_00],
                           checking: 1, checking_amount: usd[120_00], payments: [payment])
  end

  before do
    CoreClient.stub!(risk:)
    allow(risk).to receive_messages(get_shop_protection: seen, update_shop_protection: seen)
    sign_in_as(:owner)
  end

  it "shows what was stopped, in words" do
    member_of_organisation(:owner, permissions: [])
    get path, headers: session_headers
    expect(json).to include("strictness" => "standard", "guest_limit" => nil, "checked" => 40, "stopped" => 2, "checking" => 1)
    expect(json["payments"]).to eq([{ "order_id" => "o-1", "amount" => 120_00, "currency" => "USD", "status" => "checking",
                                      "reasons" => ["A large amount"], "created_at" => 1_800_000_000 }])
  end

  it "is changed by those who manage the account, and noted" do
    member_of_organisation(:owner, permissions: %w[account.manage])
    put path, params: { strictness: "strict", guest_limit: 100_00 }, headers: session_headers
    expect(response).to have_http_status(:ok)
    expect(risk).to have_received(:update_shop_protection)
      .with(have_attributes(merchant_id:, strictness: "STRICT", guest_limit: 100_00), any_args)
    expect(accounts_stub).to have_received(:record_audit_event).with(have_attributes(action: "protection.changed"), any_args)
  end

  it "is left alone by everybody else" do
    member_of_organisation(:owner, permissions: [])
    put path, params: { strictness: "relaxed" }, headers: session_headers
    expect(response).to have_http_status(:forbidden)
  end
end
