# frozen_string_literal: true

require "rails_helper"

# How our web server signs a browser in, and what one address may do.
RSpec.describe "Buyer sessions and address limits", type: :request do
  let(:buyers_stub) { instance_double(PB::BuyersService::Stub) }
  let(:web_server) { { "X-Web-Token" => "web-spec-token", "X-Client-Ip" => "198.51.100.7" } }
  let(:demo_sign_in) { "mutation { demoSignIn(input: {}) { token viewer { id } } }" }
  let(:start) { 'mutation { startSignIn(input: { email: "a@example.com" }) { signInId errors { code } } }' }

  around do |example|
    saved = ENV.to_h.slice("OPS_API_TOKEN", "JWALLET_ALLOW_DEMO_SIGNIN")
    ENV.update("OPS_API_TOKEN" => "web-spec-token", "JWALLET_ALLOW_DEMO_SIGNIN" => "1")
    example.run
  ensure
    %w[OPS_API_TOKEN JWALLET_ALLOW_DEMO_SIGNIN].each { |name| ENV[name] = saved[name] }
  end

  before do
    CoreClient.stub!(buyers: buyers_stub)
    allow(buyers_stub).to receive(:get_buyer_account).and_raise(GRPC::NotFound)
    allow(buyers_stub).to receive(:start_sign_in).and_return(PB::StartSignInResponse.new(sign_in_id: "s-1"))
  end

  def post_graphql(query, headers = {})
    post "/graphql", params: { query: }.to_json, headers: { "Content-Type" => "application/json" }.merge(headers)
    json
  end

  def bearer(token) = { "Authorization" => "Bearer #{token}" }

  def start_codes(times, headers)
    Array.new(times) { post_graphql(start, headers).dig("data", "startSignIn", "errors", 0, "code") }
  end

  it "gives our web server the token in a header, never in the answer" do
    body = post_graphql(demo_sign_in, web_server)
    token = response.headers["X-Buyer-Session"]

    expect(body.dig("data", "demoSignIn", "token")).to eq("cookie")
    expect(response.body).not_to include(token)
    expect(post_graphql("{ viewer { id } }", bearer(token)).dig("data", "viewer", "id"))
      .to eq(body.dig("data", "demoSignIn", "viewer", "id"))
  end

  describe "where a request came from, for fraud checks" do
    let(:sent) { {} }

    before do
      allow(buyers_stub).to receive(:start_sign_in) do
        RequestOrigin::Sender.new.request_response(metadata: sent) { PB::StartSignInResponse.new(sign_in_id: "s-1") }
      end
    end

    def origin(headers)
      sent.clear
      post_graphql(start, headers)
      sent.dup
    end

    it "tells core about the same place in the same way, and never the address itself" do
      device = { "X-Client-Device" => "2f1e9d6c-0b7a-4c55-9d5e-1a2b3c4d5e6f" }
      first = origin(web_server.merge(device))
      expect(first.keys).to contain_exactly("x-risk-address", "x-risk-device")
      expect(first.values).to all(match(/\A\h{32}\z/))
      expect(origin(web_server.merge(device))).to eq(first)
      expect(origin(web_server.merge("X-Client-Ip" => "198.51.100.8"))["x-risk-address"]).not_to eq(first["x-risk-address"])
    end

    it "does not believe a browser id that did not come through our web server" do
      expect(origin("X-Client-Device" => "2f1e9d6c-0b7a-4c55-9d5e-1a2b3c4d5e6f")).not_to include("x-risk-device")
      expect(origin(web_server.merge("X-Client-Device" => "no"))).not_to include("x-risk-device")
      expect(RequestOrigin.address).to be_nil
    end
  end

  it "gives other clients the token in the answer, whatever they claim to be" do
    body = post_graphql(demo_sign_in, "X-Web-Token" => "guess")
    expect(body.dig("data", "demoSignIn", "token").length).to be > 40
    expect(response.headers).not_to include("X-Buyer-Session")
  end

  it "stops a token working once signed out, and leaves the buyer's other sessions alone" do
    ending, other = Array.new(2) { |i| BuyerToken.default.issue("7d5c1a2e-3f4b-4c5d-8e9f-0a1b2c3d4e5f", now: Time.now + i) }
    post_graphql("mutation { signOut(input: {}) { signedOut } }", bearer(ending))

    expect(post_graphql("{ viewer { id } }", bearer(ending))).to eq("data" => { "viewer" => nil })
    expect(post_graphql("{ viewer { id } }", bearer(other)).dig("data", "viewer")).not_to be_nil
  end

  it "limits codes per browser address, also when one request asks many times" do
    aliased = "mutation { #{(1..12).map do |i|
      "a#{i}: startSignIn(input: { email: \"a#{i}@example.com\" }) { errors { code } }"
    end.join(' ')} }"
    codes = post_graphql(aliased, web_server).fetch("data").values.map { it.dig("errors", 0, "code") }

    expect(codes).to eq(([nil] * 10) + (["RATE_LIMITED"] * 2))
    expect(start_codes(1, web_server.merge("X-Client-Ip" => "198.51.100.8"))).to eq([nil])
  end

  it "counts an IPv6 network as one address, and ignores addresses other clients claim" do
    ipv6 = (1..10).flat_map { |i| start_codes(1, web_server.merge("X-Client-Ip" => "2001:db8:1:1::#{i}")) }
    expect(ipv6).to all(be_nil)
    expect(start_codes(1, web_server.merge("X-Client-Ip" => "2001:db8:1:1::ff"))).to eq(["RATE_LIMITED"])

    spoofed = (1..11).flat_map { |i| start_codes(1, "X-Client-Ip" => "198.51.100.#{i}") }
    expect(spoofed.last).to eq("RATE_LIMITED")
  end

  it "limits the whole buyer API per address" do
    stub_const("AddressLimits::LIMITS", AddressLimits::LIMITS.merge(buyer_api: [2, 1.minute]))
    2.times { post_graphql("{ viewer { id } }", web_server) }
    expect(post_graphql("{ viewer { id } }", web_server).dig("errors", 0, "extensions", "code")).to eq("RATE_LIMITED")
    expect(response).to have_http_status(:too_many_requests)
  end

  it "turns away an address that keeps sending wrong API keys, but not a key known to be good" do
    stub_const("AddressLimits::LIMITS", AddressLimits::LIMITS.merge(api_key_refusals: [2, 5.minutes]))
    allow(orders_stub).to receive(:list_orders).and_return(PB::ListOrdersResponse.new)
    get "/v1/orders", headers: auth_headers
    2.times { get "/v1/orders", headers: { "Authorization" => "Bearer sk_test_wrong" } }
    expect(response).to have_http_status(:unauthorized)

    get "/v1/orders", headers: { "Authorization" => "Bearer sk_test_other" }
    expect(response).to have_http_status(:too_many_requests)
    get "/v1/orders", headers: auth_headers
    expect(response).to have_http_status(:ok)
  end

  it "limits team sign-in codes per address" do
    allow(accounts_stub).to receive(:start_team_sign_in).and_return(PB::StartSignInResponse.new(sign_in_id: "s-1"))
    statuses = Array.new(11) { post("/app/sign_in", params: { email: "a@example.com" }) }
    expect(statuses).to eq(([200] * 10) + [429])
  end
end
