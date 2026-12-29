# frozen_string_literal: true

require "rails_helper"

# Signing in with a passkey, and the lock that comes with it.
RSpec.describe "Passkeys", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:buyers_stub) { instance_double(PB::BuyersService::Stub) }
  let(:passkeys_stub) { instance_double(PB::PasskeysService::Stub) }
  let(:buyer_id) { "7d5c1a2e-3f4b-4c5d-8e9f-0a1b2c3d4e5f" }
  let(:web_server) { { "X-Web-Token" => "web-spec-token", "X-Client-Ip" => "198.51.100.7" } }
  let(:sign_in) do
    'mutation { signInWithPasskey(input: { challengeId: "c-1", credential: "{}" }) { token viewer { id } errors { code } } }'
  end
  let(:viewer) { "{ viewer { id sessionLocks } }" }

  around do |example|
    saved = ENV.fetch("OPS_API_TOKEN", nil)
    ENV["OPS_API_TOKEN"] = "web-spec-token"
    example.run
  ensure
    ENV["OPS_API_TOKEN"] = saved
  end

  before do
    CoreClient.stub!(buyers: buyers_stub, passkeys: passkeys_stub)
    allow(buyers_stub).to receive(:get_buyer_account).and_raise(GRPC::NotFound)
    allow(passkeys_stub).to receive(:verify_passkey)
      .and_return(PB::VerifyPasskeyResponse.new(buyer_id:, email: "ana@example.com"))
  end

  def post_graphql(query, headers = {})
    post "/graphql", params: { query: }.to_json, headers: { "Content-Type" => "application/json" }.merge(headers)
    json
  end

  def bearer(token) = { "Authorization" => "Bearer #{token}" }
  def error_code(body) = body.dig("errors", 0, "extensions", "code")

  def signed_in
    post_graphql(sign_in, web_server)
    response.headers.fetch("X-Buyer-Session")
  end

  it "signs in for a month, with a session that says it locks" do
    token = signed_in
    expect(response.headers["X-Buyer-Session-Seconds"]).to eq((30 * 24 * 60 * 60).to_s)
    expect(post_graphql(viewer, bearer(token)).dig("data", "viewer")).to eq("id" => buyer_id, "sessionLocks" => true)
  end

  it "locks after five minutes without a request, and stays open while it is used" do
    token = signed_in
    3.times do
      travel 4.minutes
      expect(post_graphql(viewer, bearer(token)).dig("data", "viewer", "id")).to eq(buyer_id)
    end
    travel 6.minutes
    expect(error_code(post_graphql(viewer, bearer(token)))).to eq("LOCKED")
    # Asking again does not open it.
    expect(error_code(post_graphql(viewer, bearer(token)))).to eq("LOCKED")
  end

  it "opens again only for the passkey of the person signed in, and keeps the same session" do
    token = signed_in
    travel 6.minutes
    body = post_graphql(sign_in, web_server.merge(bearer(token)))

    expect(body.dig("data", "signInWithPasskey")).to include("token" => nil, "errors" => [])
    expect(response.headers).not_to include("X-Buyer-Session")
    expect(passkeys_stub).to have_received(:verify_passkey).with(having_attributes(buyer_id:), anything)
    expect(post_graphql(viewer, bearer(token)).dig("data", "viewer", "id")).to eq(buyer_id)
  end

  it "stays locked when the passkey is refused" do
    token = signed_in
    travel 6.minutes
    allow(passkeys_stub).to receive(:verify_passkey).and_raise(GRPC::Unauthenticated.new("no",
                                                                                         { "error-code" => "passkey_refused" }))

    expect(post_graphql(sign_in, bearer(token)).dig("data", "signInWithPasskey", "errors", 0, "code")).to eq("PASSKEY_REFUSED")
    expect(error_code(post_graphql(viewer, bearer(token)))).to eq("LOCKED")
  end

  it "does nothing that needs the buyer while locked, but still signs out" do
    token = signed_in
    travel 6.minutes
    move = 'mutation { addTestFunds(input: { amountMinor: "100", currency: "USD", idempotencyKey: "k" }) { errors { code } } }'
    expect(error_code(post_graphql(move, bearer(token)))).to eq("LOCKED")

    expect(post_graphql("mutation { signOut(input: {}) { signedOut } }", bearer(token)).dig("data", "signOut",
                                                                                            "signedOut")).to be(true)
    travel 1.day
    expect(post_graphql(viewer, bearer(token))).to eq("data" => { "viewer" => nil })
  end

  it "replaces the session when a passkey is added, and again when the last one goes" do
    listed = PB::ListPasskeysResponse.new(passkeys: [PB::Passkey.new(id: "p-1", name: "iPhone")])
    allow(passkeys_stub).to receive_messages(add_passkey: PB::Passkey.new(id: "p-1"), list_passkeys: listed,
                                             remove_passkey: PB::ListPasskeysResponse.new)
    add = 'mutation { addPasskey(input: { challengeId: "c-1", credential: "{}" }) { passkeys { name } errors { code } } }'
    ordinary = bearer(BuyerToken.default.issue(buyer_id))
    body = post_graphql(add, web_server.merge(ordinary, "User-Agent" => "Mozilla/5.0 (iPhone; CPU)"))

    expect(body.dig("data", "addPasskey", "passkeys")).to eq([{ "name" => "iPhone" }])
    expect(passkeys_stub).to have_received(:add_passkey).with(having_attributes(buyer_id:, name: "iPhone"), anything)
    locking = response.headers.fetch("X-Buyer-Session")

    post_graphql('mutation { removePasskey(input: { id: "p-1" }) { errors { code } } }', web_server.merge(bearer(locking)))
    ordinary = response.headers.fetch("X-Buyer-Session")
    travel 6.minutes
    expect(post_graphql(viewer, bearer(ordinary)).dig("data", "viewer", "sessionLocks")).to be(false)
  end

  it "limits tries per address" do
    stub_const("AddressLimits::LIMITS", AddressLimits::LIMITS.merge(passkey: [1, 15.minutes]))
    post_graphql(sign_in, web_server)
    expect(post_graphql(sign_in, web_server).dig("data", "signInWithPasskey", "errors", 0, "code")).to eq("RATE_LIMITED")
  end
end
