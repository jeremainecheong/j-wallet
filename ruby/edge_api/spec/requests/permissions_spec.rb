# frozen_string_literal: true

# The endpoints for a shop's team, and the action each asks the rules about.
module TeamEndpoints
  # About the person rather than a shop, or before there is a session.
  OWN_ACCOUNT = %w[app/sign_ins app/sessions app/profile app/pushes app/invites#preview app/invites#accept
                   app/organisations#create v1/unknown_routes].freeze
  # Core asks, in the transaction that makes the change.
  ASKED_IN_CORE = %w[app/team app/members app/invites#create app/invites#destroy app/audit_events app/api_keys
                     app/organisations#update].freeze
  IDS = Hash.new("77777777-7777-4777-8777-777777777777")
            .merge(":organisation_id" => "55555555-5555-4555-8555-555555555555").freeze

  # [["till/refunds#create", "post", "/till/sales/.../refunds"], ...]
  def self.all
    Rails.application.routes.routes.filter_map do |route|
      path = route.path.spec.to_s.delete_suffix("(.:format)")
      next unless path.start_with?("/v1/", "/app/", "/till", "/invoicing")

      controller, action = route.defaults.values_at(:controller, :action)
      next if [controller, "#{controller}##{action}"].intersect?(OWN_ACCOUNT + ASKED_IN_CORE)

      ["#{controller}##{action}", route.verb.downcase, path.gsub(/:\w+/) { IDS[it] }]
    end
  end
end

# Who may do what is in ruby/gems/jwallet-policy/rules. This makes sure that
# every endpoint for a shop's team asks there, under its own name.
RSpec.describe "Permissions", :off_contract, type: :request do
  # Core that has nothing. Reaching it means that nobody was refused before.
  let(:core) do
    Class.new do
      def method_missing(*, **) = raise(GRPC::NotFound.new("nothing", { "error-code" => "resource_missing" }))
      def respond_to_missing?(...) = true
    end.new
  end

  it "has a rule for every endpoint, and no rule for one that is gone" do
    # Thanking one customer is the same request as writing to many.
    named = Jwallet::Policy::Rules.current.actions.keys.grep(/#/) - ["app/customer_messages#thank"]
    expect(TeamEndpoints.all.map(&:first).uniq).to match_array(named)
  end

  def ask_as(role, verb, path)
    Rails.cache.clear
    sign_in_as(role)
    member_of_organisation(role)
    public_send(verb, path, headers: session_headers("Idempotency-Key" => "k"))
    json.dig("error", "code") if response.forbidden?
  end

  TeamEndpoints.all.each do |name, verb, path|
    it "asks about #{name} for #{verb.upcase} #{path}" do
      may, may_not = Jwallet::Policy::TEAM_ROLES.keys.partition { Jwallet::Policy.member(it).may?(name) }
      names = CoreClient.singleton_methods(false) - %i[address deadline build stub! reset! accounts merchants]
      CoreClient.stub!(accounts: accounts_stub, merchants: merchants_stub, **names.to_h { [it, core] })
      may_not.each { |role| expect(ask_as(role, verb, path)).to eq("permission_denied"), role }
      # The first of them is enough: which roles may is for the rules, and tried there.
      expect(ask_as(may.first, verb, path)).to be_nil
    end
  end

  it "leaves a stopped shop to be looked at and not changed" do
    CoreClient.stub!(accounts: accounts_stub, merchants: merchants_stub, orders: core, till: core)
    sign_in_as(:owner, status: "SUSPENDED")
    get "/v1/orders", headers: session_headers
    expect(response).to have_http_status(:not_found)
    post "/v1/orders", headers: session_headers
    expect(response).to have_http_status(:forbidden)
  end

  it "asks nothing of an API key on the public API" do
    CoreClient.stub!(merchants: merchants_stub, orders: core)
    get "/v1/orders", headers: auth_headers
    expect(response).to have_http_status(:not_found)
  end

  # While a release is half out, an older core answers.
  it "understands a core that does not send the shop's status yet" do
    writes = lambda do |*permissions|
      access = PB::MerchantAccess.new(merchant_id:, role: "OWNER", permissions:)
      answer = PB::AuthenticateSessionResponse.new(session_id: "s", user: PB::TeamUser.new(id: "u"), access:)
      allow(accounts_stub).to receive(:authenticate_session).and_return(answer)
      TeamSessions.resolve("ses_x", merchant_id:, fresh: true).may?("v1/orders#create")
    end
    expect(writes.call("business.view", "payments.manage")).to be(true)
    expect([writes.call("business.view"), writes.call]).to eq([false, false])
  end
end
