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

  # Asks for a code. The error's code, or nil.
  def join(email, headers)
    query = "mutation { startSignIn(input: { email: \"#{email}\" }) { errors { code } } }"
    post_graphql(query, headers).dig("data", "startSignIn", "errors", 0, "code")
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

  it "limits people mailed a code per address, also when one request asks many times" do
    aliased = "mutation { #{(1..32).map do |i|
      "a#{i}: startSignIn(input: { email: \"a#{i}@example.com\" }) { errors { code } }"
    end.join(' ')} }"
    codes = post_graphql(aliased, web_server).fetch("data").values.map { it.dig("errors", 0, "code") }

    expect(codes).to eq(([nil] * 30) + (["RATE_LIMITED"] * 2))
    expect(start_codes(1, web_server.merge("X-Client-Ip" => "198.51.100.8"))).to eq([nil])
  end

  it "counts an IPv6 network as one address, and ignores addresses other clients claim" do
    ipv6 = (1..30).map { |i| join("b#{i}@example.com", web_server.merge("X-Client-Ip" => "2001:db8:1:1::#{i}")) }
    expect(ipv6).to all(be_nil)
    expect(join("c@example.com", web_server.merge("X-Client-Ip" => "2001:db8:1:1::ff"))).to eq("RATE_LIMITED")

    spoofed = (1..31).map { |i| join("d#{i}@example.com", "X-Client-Ip" => "198.51.100.#{i}") }
    expect(spoofed.last).to eq("RATE_LIMITED")
  end

  describe "a busy cafe on one Wi-Fi" do
    before do
      travel_to Time.utc(2027, 5, 1, 12)
      allow(buyers_stub).to receive(:start_sign_in) { |request, **| PB::StartSignInResponse.new(sign_in_id: request.email) }
      allow(buyers_stub).to receive(:verify_sign_in) do |request, **|
        account = PB::BuyerAccount.new(buyer_id: SecureRandom.uuid, email: request.sign_in_id)
        PB::VerifySignInResponse.new(account:, created: true)
      end
    end

    def phone(id) = web_server.merge("X-Client-Device" => "phone-number-#{id.to_s.rjust(8, '0')}")

    def type_code(email, headers)
      query = "mutation { verifySignIn(input: { signInId: \"#{email}\", code: \"123456\" }) { errors { code } } }"
      post_graphql(query, headers).dig("data", "verifySignIn", "errors", 0, "code")
    end

    it "lets a hundred people join within a quarter of an hour, one in five of whom gives up" do
      answers = (1..100).flat_map do |n|
        travel 8.seconds
        asked = join("guest#{n}@example.com", phone(n))
        [asked, (type_code("Guest#{n}@example.com".downcase, phone(n)) unless (n % 5).zero?)]
      end
      expect(answers.uniq).to eq([nil])
    end

    it "stops one browser there from writing to strangers, while the others go on joining" do
      strangers = (1..40).map { join("stranger#{it}@example.com", phone("spammer")) }
      expect(strangers).to eq(([nil] * 8) + (["RATE_LIMITED"] * 32))
      guests = (1..50).flat_map { [join("guest#{it}@example.com", phone(it)), type_code("guest#{it}@example.com", phone(it))] }
      expect(guests.uniq).to eq([nil])
    end

    it "mails no more strangers when the browser is cleaned each time, or own addresses are confirmed in between" do
      mailed = (1..80).count do |n|
        join("own#{n}@example.com", phone("own#{n}"))
        type_code("own#{n}@example.com", phone("own#{n}"))
        join("stranger#{n}@example.com", phone("fresh#{n}")).nil?
      end
      expect(mailed).to eq(30)
    end

    it "gives nothing extra for a code typed back after the period ended" do
      (1..30).each { join("own#{it}@example.com", phone(it)) }
      travel 14.minutes
      (1..30).each { type_code("own#{it}@example.com", phone(it)) }
      travel 1.minute
      expect((1..40).count { join("stranger#{it}@example.com", phone("s#{it}")).nil? }).to eq(30)
    end

    it "mails at most 150 strangers in a day" do
      mailed = (0...96).sum do |quarter|
        travel_to(Time.utc(2027, 5, 1) + (quarter * 15.minutes))
        (1..10).count { join("stranger#{quarter}-#{it}@example.com", phone("s#{quarter}-#{it}")).nil? }
      end
      expect(mailed).to eq(150)
    end

    it "counts asking again for the same address once" do
      9.times { expect(join(" Guest@example.com", phone(1))).to be_nil }
      7.times { expect(join("guest#{it}@example.com", phone(1))).to be_nil }
      expect(join("one-more@example.com", phone(1))).to eq("RATE_LIMITED")
    end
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
