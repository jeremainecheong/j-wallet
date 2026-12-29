# frozen_string_literal: true

RSpec.describe "Sales tax settings", type: :request do
  let(:tax) { instance_double(PB::TaxService::Stub) }
  let(:base) { "/app/organisations/#{organisation_id}/tax" }
  let(:settings) do
    PB::TaxSettings.new(rates: [PB::TaxRate.new(id: "r-1", name: "Sales tax", percent_ppm: 88_750)],
                        default_rate_id: "r-1", inclusive: false, number: "")
  end
  let(:shown) do
    { "rates" => [{ "id" => "r-1", "name" => "Sales tax", "percent_ppm" => 88_750 }], "default_rate" => "r-1",
      "inclusive" => false, "number" => "" }
  end

  before do
    CoreClient.stub!(tax:)
    allow(tax).to receive_messages(get_tax_settings: settings, update_tax_settings: settings, save_tax_rate: settings,
                                   archive_tax_rate: settings)
    sign_in_as(:owner)
    member_of_organisation(:owner, permissions: %w[account.manage])
  end

  it "shows them" do
    get base, headers: session_headers
    expect([response.status, json]).to eq([200, shown])
  end

  it "changes them, and notes who did" do
    put base, params: { default_rate: "r-1", inclusive: false, number: "M9-1" }, headers: session_headers
    expect(json).to eq(shown)
    expect(tax).to have_received(:update_tax_settings)
      .with(have_attributes(merchant_id:, default_rate_id: "r-1", inclusive: false, number: "M9-1"), any_args)
    post "#{base}/rates", params: { name: "Food", percent_ppm: 20_000 }, headers: session_headers
    post "#{base}/rates/r-1", params: { name: "Food", percent_ppm: 30_000 }, headers: session_headers
    expect(tax).to have_received(:save_tax_rate).with(have_attributes(merchant_id:, id: "", percent_ppm: 20_000), any_args)
    expect(tax).to have_received(:save_tax_rate).with(have_attributes(id: "r-1", percent_ppm: 30_000), any_args)
    delete "#{base}/rates/r-1", headers: session_headers
    expect(json).to eq(shown)
    expect(accounts_stub).to have_received(:record_audit_event).with(have_attributes(action: "tax.changed"), any_args)
                                                               .exactly(4).times
  end

  it "refuses what is not a rate or an answer" do
    put base, params: { inclusive: "maybe" }, headers: session_headers
    expect(json.dig("error", "param")).to eq("inclusive")
    ["8.875", "", "-1", "1000001"].each do |percent_ppm|
      post "#{base}/rates", params: { name: "x", percent_ppm: }, headers: session_headers
      expect(json.dig("error", "param")).to eq("percent_ppm"), percent_ppm
    end
  end

  it "lets the rest of the team look, not touch" do
    member_of_organisation(:viewer, permissions: [])
    get base, headers: session_headers
    expect(response).to have_http_status(:ok)
    delete "#{base}/rates/r-1", headers: session_headers
    expect(response).to have_http_status(:forbidden)
    expect(tax).not_to have_received(:archive_tax_rate)
  end
end
