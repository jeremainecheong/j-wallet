# frozen_string_literal: true

RSpec.describe "Team accounts", type: :request do
  let(:headers) { { "Authorization" => "Bearer #{session_token}" } }
  let(:base) { "/app/organisations/#{organisation_id}" }

  def show_codes(value)
    ENV["JWALLET_SHOW_SIGN_IN_CODES"] = value
    yield
  ensure
    ENV.delete("JWALLET_SHOW_SIGN_IN_CODES")
  end

  describe "signing in" do
    before do
      allow(accounts_stub).to receive_messages(
        start_team_sign_in: PB::StartSignInResponse.new(sign_in_id: "s1", code: "123456", expires_at_unix: 5),
        verify_team_sign_in: PB::VerifyTeamSignInResponse.new(token: session_token, created: true, expires_at_unix: 9,
                                                              user: PB::TeamUser.new(id: "u1", email: "ana@example.com"))
      )
    end

    it "shows the code only in a sandbox" do
      post "/app/sign_in", params: { email: "ana@example.com" }
      expect(json).to eq("sign_in_id" => "s1", "expires_at" => 5, "dev_code" => nil)
      show_codes("1") { post "/app/sign_in", params: { email: "ana@example.com" } }
      expect(json["dev_code"]).to eq("123456")
    end

    it "trades a code for a session" do
      post "/app/sign_in/verify", params: { sign_in_id: "s1", code: "123 456" }, headers: { "User-Agent" => "Firefox" }
      expect(json).to include("token" => session_token, "created" => true, "user" => include("email" => "ana@example.com"))
      expect(accounts_stub).to have_received(:verify_team_sign_in)
        .with(have_attributes(code: "123456", user_agent: "Firefox"), anything)
    end

    it "passes on a wrong code and a limit" do
      allow(accounts_stub).to receive(:verify_team_sign_in).and_raise(grpc_error(GRPC::Unauthenticated, "no", "code_invalid"))
      post "/app/sign_in/verify", params: { sign_in_id: "s1", code: "000000" }
      expect([response.status, json.dig("error", "code")]).to eq([401, "code_invalid"])
      allow(accounts_stub).to receive(:start_team_sign_in)
        .and_raise(grpc_error(GRPC::ResourceExhausted, "no", "too_many_requests"))
      post "/app/sign_in", params: { email: "ana@example.com" }
      expect(response).to have_http_status(:too_many_requests)
    end
  end

  # Every /app route except the ones used before sign-in.
  before_sign_in = %r{\A/app/(sign_in|invites/preview)}
  Rails.application.routes.routes.select { it.path.spec.to_s.start_with?("/app/") }.each do |route|
    next if route.path.spec.to_s.match?(before_sign_in)

    it "#{route.verb} #{route.path.spec} needs a session, not an API key" do
      [{}, auth_headers].each do |credentials|
        public_send(route.verb.downcase, route.path.spec.to_s.delete_suffix("(.:format)").gsub(/:\w+/, "x"), headers: credentials)
        expect(response).to have_http_status(:unauthorized)
      end
    end
  end

  context "when signed in" do
    before { sign_in_as(:owner) }

    it "acts as the signed-in user, whatever the request claims" do
      allow(accounts_stub).to receive(:remove_member).and_return(PB::AccountsEmpty.new)
      delete "#{base}/members/m1", params: { user_id: "someone-else" }, headers: headers
      expect(response).to have_http_status(:no_content)
      expect(accounts_stub).to have_received(:remove_member).with(
        have_attributes(member_id: "m1",
                        actor: have_attributes(user_id: "44444444-4444-4444-8444-444444444444", organisation_id:)),
        anything
      )
    end

    it "shows an invite's link token only in a sandbox" do
      invite = PB::Invite.new(id: "i1", email: "bo@example.com", role: "SUPPORT", organisation_id:)
      allow(accounts_stub).to receive(:create_invite).and_return(PB::CreateInviteResponse.new(invite:, token: "inv_x"))
      post "#{base}/invites", params: { email: "bo@example.com", role: "support" }, headers: headers
      expect(json).to include("role" => "support")
      expect(json).not_to have_key("dev_token")
      show_codes("1") { post "#{base}/invites", params: { email: "bo@example.com", role: "support" }, headers: headers }
      expect(json["dev_token"]).to eq("inv_x")
    end

    it "stops a revoked key at once" do
      allow(orders_stub).to receive(:list_orders).and_return(PB::ListOrdersResponse.new)
      get "/v1/orders", headers: auth_headers
      expect(response).to have_http_status(:ok)
      allow(merchants_stub).to receive(:authenticate_api_key)
        .and_raise(grpc_error(GRPC::Unauthenticated, "no", "api_key_invalid"))
      get "/v1/orders", headers: auth_headers
      expect(response).to have_http_status(:ok) # still cached

      allow(accounts_stub).to receive(:revoke_team_api_key)
        .and_return(PB::RevokeTeamApiKeyResponse.new(secret_sha256: Digest::SHA256.hexdigest(secret)))
      delete "#{base}/api_keys/k1", params: { merchant_id: }, headers: headers
      get "/v1/orders", headers: auth_headers
      expect(response).to have_http_status(:unauthorized)
    end

    it "does not cache a rolled key past its expiry" do
      allow(orders_stub).to receive(:list_orders).and_return(PB::ListOrdersResponse.new)
      allow(merchants_stub).to receive(:authenticate_api_key)
        .and_return(PB::AuthenticateApiKeyResponse.new(merchant_id:, expires_at_unix: Time.now.to_i + 5))
      get "/v1/orders", headers: auth_headers
      travel(6.seconds) { get "/v1/orders", headers: auth_headers }
      expect(merchants_stub).to have_received(:authenticate_api_key).twice
    end

    it "refuses a permission the role lacks" do
      allow(accounts_stub).to receive(:rename_organisation)
        .and_raise(grpc_error(GRPC::PermissionDenied, "no", "permission_denied"))
      patch base, params: { name: "x" }, headers: headers
      expect(response).to have_http_status(:forbidden)
      expect(json.dig("error", "type")).to eq("permission_error")
    end

    it "is never cached by browsers or proxies" do
      allow(accounts_stub).to receive(:get_profile).and_return(PB::Profile.new(user: PB::TeamUser.new))
      get "/app/profile", headers: headers
      expect(response.headers["Cache-Control"]).to eq("no-store")
    end
  end
end
