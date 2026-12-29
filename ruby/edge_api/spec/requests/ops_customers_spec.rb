# frozen_string_literal: true

require "rails_helper"

# Core decides who may see and do what (ruby/core/spec/support_service_spec.rb);
# this checks the way in, what is passed on and what comes back.
RSpec.describe "Ops customers", type: :request do
  around do |example|
    saved = ENV.fetch("OPS_API_TOKEN", nil)
    ENV["OPS_API_TOKEN"] = "ops-spec-token"
    example.run
  ensure
    ENV["OPS_API_TOKEN"] = saved
    ENV.delete("JWALLET_SHARED_DEMO")
  end

  let(:support) { instance_double(PB::SupportService::Stub) }
  let(:id) { "11111111-1111-4111-8111-111111111111" }
  let(:web) { { "Authorization" => "Bearer ops-spec-token", "X-Client-Ip" => "203.0.113.9", "X-Ops-Session" => "ops_live" } }
  let(:ref) { PB::CustomerRef.new(kind: "buyer", id:) }
  let(:usd) { PB::Money.new(amount_minor: 9_007_199_254_740_993, currency: "USD") }
  let(:customer) do
    stop = PB::ProductStop.new(id: "s1", reason: "account_review", note: "Called us", stopped_by: "Nadia",
                               stopped_at_unix: 1_800_000_000)
    PB::SupportCustomer.new(customer: ref, name: "Ines Calder", email: "ines@example.com", may_act: true,
                            joined_at_unix: 1_700_000_000,
                            verification: "BASIC", balances: [PB::CustomerBalance.new(bucket: "wallet", amount: usd)],
                            products: [PB::CustomerProduct.new(product: "send_money", allowed: false, stops: [stop])])
  end
  let(:opened) do
    { "name" => "Ines Calder", "may_act" => true, "last_seen_at" => nil, "joined_at" => "2023-11-14T22:13:20Z",
      "balances" => [{ "bucket" => "wallet", "amount_minor" => "9007199254740993", "currency" => "USD" }] }
  end

  before { CoreClient.stub!(support:) }

  def search(text = "ines", headers: web) = post("/ops/customers/search", params: { text: }, headers:, as: :json)

  it "finds customers for the operator behind the session" do
    record = PB::MatchedRecord.new(type: "order", id: "o1", amount: usd)
    match = PB::CustomerMatch.new(customer: ref, name: "Ines Calder", email: "ines@example.com", matched_on: "number", record:)
    allow(support).to receive(:find_customers).and_return(PB::FindCustomersResponse.new(matches: [match], more: true))
    search
    expect(json).to eq("more" => true, "matches" => [{
                         "kind" => "buyer", "id" => id, "name" => "Ines Calder", "email" => "ines@example.com",
                         "mode" => "", "stopped" => false, "matched_on" => "number", "record" => {
                           "type" => "order", "id" => "o1",
                           "amount" => { "amount_minor" => "9007199254740993", "currency" => "USD" }
                         }
                       }])
    expect(support).to have_received(:find_customers)
      .with(have_attributes(text: "ines", staff: PB::StaffContext.new(session_token: "ops_live", ip: "203.0.113.9")), any_args)
  end

  it "opens a customer" do
    allow(support).to receive(:get_customer).and_return(customer)
    get "/ops/customers/buyer/#{id}", headers: web
    expect(json).to include(opened)
    expect(json.dig("products", 0, "stops", 0)).to include("note" => "Called us", "stopped_at" => "2027-01-15T08:00:00Z")
  end

  it "answers every field for a customer we know little about" do
    allow(support).to receive(:get_customer).and_return(PB::SupportCustomer.new(customer: ref))
    get "/ops/customers/buyer/#{id}", headers: web
    expect(json).to include("name" => "", "email" => "", "may_act" => false, "people" => [], "products" => [], "joined_at" => nil)
  end

  it "stops a product and undoes it" do
    allow(support).to receive_messages(stop_product: customer, allow_product: customer)
    post "/ops/customers/buyer/#{id}/stops", headers: web, as: :json, params: {
      product: "send_money", reason: "account_review", note: "Called us", key: "k1"
    }
    expect(response).to have_http_status(:ok)
    expect(support).to have_received(:stop_product)
      .with(have_attributes(customer: ref, product: "send_money", reason: "account_review", note: "Called us",
                            key: "k1"), any_args)
    post "/ops/customers/buyer/#{id}/stops/s1/undo", headers: web
    expect(support).to have_received(:allow_product).with(have_attributes(customer: ref, stop_id: "s1"), any_args)
  end

  it "refuses callers other than the web server before asking core" do
    [nil, "Bearer wrong", "Bearer "].each do |auth|
      search(headers: web.merge("Authorization" => auth).compact)
      expect(response).to have_http_status(:unauthorized)
    end
  end

  it "says what went wrong in words" do
    { GRPC::Unauthenticated.new("x") => [401, "OPERATOR_SESSION"], GRPC::PermissionDenied.new("x") => [403, "ROLE"],
      GRPC::NotFound.new("x") => [404, "NOT_FOUND"], GRPC::InvalidArgument.new("type more") => [422, "INVALID"],
      GRPC::Unavailable.new("x") => [503, "RETRY"] }.each do |error, answer|
      allow(support).to receive(:find_customers).and_raise(error)
      search
      expect([response.status, json.dig("error", "code")]).to eq(answer)
    end
  end

  it "limits how fast one operator can search" do
    allow(support).to receive(:find_customers).and_return(PB::FindCustomersResponse.new)
    OpsCustomersController::SEARCHES_PER_MINUTE.times { search }
    expect(response).to have_http_status(:ok)
    search
    expect(response).to have_http_status(:too_many_requests)
    search(headers: web.merge("X-Ops-Session" => "ops_other"))
    expect(response).to have_http_status(:ok)
  end

  it "lets visitors to the shared demo look but change nothing" do
    ENV["JWALLET_SHARED_DEMO"] = "1"
    allow(support).to receive_messages(find_customers: PB::FindCustomersResponse.new)
    search
    expect(response).to have_http_status(:ok)
    ["", "/s1/undo"].each do |path|
      post "/ops/customers/buyer/#{id}/stops#{path}", headers: web, as: :json
      expect([response.status, json.dig("error", "message")]).to eq([403, SharedDemo::MESSAGE])
    end
  end

  it "keeps what was typed out of the log" do
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    expect(filter.filter("text" => "Ines", "note" => "Called us").values.uniq).to eq(["[FILTERED]"])
  end
end
