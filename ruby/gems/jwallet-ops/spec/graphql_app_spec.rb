# frozen_string_literal: true

require "rack/test"

RSpec.describe Jwallet::Ops::GraphqlApp do
  include Rack::Test::Methods

  let(:token) { "spec-token" }
  let(:db) { nil }
  # Rack::Lint checks every response against the Rack spec (puma runs it in development).
  let(:app) { Rack::Lint.new(described_class.new(db:, token:, authenticate:)) }
  let(:role) { "VIEWER" }
  let(:seen) { [] }
  let(:authenticate) do
    lambda do |**request|
      seen << request
      operator_class.new("op-1", "ada@example.com", "Ada", role) if request[:token] == "good-session"
    end
  end
  let(:operator_class) { Struct.new(:operator_id, :email, :name, :role) }

  def gql(query, variables = {}, auth: "Bearer #{token}", session: "good-session")
    header "Authorization", auth if auth
    header "X-Ops-Session", session if session
    post "/", JSON.generate(query:, variables:), "CONTENT_TYPE" => "application/json"
    JSON.parse(last_response.body)
  end

  it "refuses requests without the token" do
    gql("{ reconSummary { oldestOpenedAt } }", auth: nil)
    expect(last_response.status).to eq(401)
    gql("{ reconSummary { oldestOpenedAt } }", auth: "Bearer wrong")
    expect(last_response.status).to eq(401)
  end

  it "does not connect to the database for a refused request" do
    connects = 0
    lazy = Rack::Lint.new(described_class.new(token:, connect: -> { connects += 1 }))
    post_to = Rack::MockRequest.new(lazy)
    expect(post_to.post("/", input: JSON.generate(query: "{ __typename }")).status).to eq(401)
    expect(connects).to eq(0)
  end

  context "when no token is configured" do
    let(:app) { Rack::Lint.new(described_class.new(db:, token: nil, authenticate:)) }

    around do |example|
      saved = ENV.delete("OPS_API_TOKEN")
      example.run
    ensure
      ENV["OPS_API_TOKEN"] = saved if saved
    end

    it "fails closed" do
      gql("{ reconSummary { oldestOpenedAt } }", auth: "Bearer ")
      expect(last_response.status).to eq(401)
    end
  end

  it "refuses the web server's token without a live operator session" do
    [nil, "", "ended-session"].each do |session|
      body = gql("{ operator { email } }", session:)
      expect(last_response.status).to eq(401)
      expect(body.dig("errors", 0, "extensions", "code")).to eq("OPERATOR_SESSION")
    end
  end

  it "refuses every session when nothing can check them" do
    unchecked = Rack::MockRequest.new(Rack::Lint.new(described_class.new(token:)))
    response = unchecked.post("/", :input => JSON.generate(query: "{ __typename }"), "HTTP_X_OPS_SESSION" => "good-session",
                                   "HTTP_AUTHORIZATION" => "Bearer #{token}")
    expect(response.status).to eq(401)
  end

  it "says who is signed in" do
    expect(gql("{ operator { id email name role } }")["data"]["operator"])
      .to eq("id" => "op-1", "email" => "ada@example.com", "name" => "Ada", "role" => "VIEWER")
  end

  it "reports what is being viewed from the query, whatever it is named" do
    header "X-Client-Ip", "203.0.113.9"
    gql("query Harmless($query: String!) { operator { id } x: ledgerLookup(query: $query) { query } }", { query: 42 })
    expect(seen.last).to include(operation: "ledgerLookup", target: "42", ip: "203.0.113.9")
    gql("{ operator { id } __typename }")
    expect(seen.last).to include(operation: "")
  end

  it "keeps the audit log from operators who are not administrators" do
    body = gql("{ auditEvents { action } }")
    expect(body.dig("errors", 0, "extensions", "code")).to eq("FORBIDDEN")
    expect(body["data"]).to be_nil
  end

  it "accepts only POST with a JSON query" do
    get "/"
    expect(last_response.status).to eq(405)
    header "Authorization", "Bearer #{token}"
    post "/", "not json"
    expect(last_response.status).to eq(400)
  end

  it "offers no mutations" do
    expect(Jwallet::Ops::Schema.mutation).to be_nil
  end

  context "with a database", :db do
    let(:db) { ops_db }

    context "when the operator is an administrator" do
      let(:role) { "ADMIN" }

      it "lists security events, newest first" do
        actor = "spec-#{uuid}"
        %w[spec.first spec.second].each do |action|
          DbHelpers.admin[Sequel[:audit][:events]].insert(actor_type: "service", actor_id: actor, action:)
        end
        body = gql("query($a: String) { auditEvents(actorId: $a) { action actorType details } }", { a: actor })
        events = body.dig("data", "auditEvents")
        expect(events.map { it["action"] }).to eq(%w[spec.second spec.first])
      end

      it "can leave out the pages operators opened" do
        actor = "spec-#{uuid}"
        %w[console.viewed customer.searched customer.opened spec.refused].each do |action|
          DbHelpers.admin[Sequel[:audit][:events]].insert(actor_type: "operator", actor_id: actor, action:)
        end
        body = gql("query($a: String) { auditEvents(actorId: $a, pageViews: false) { action } }", { a: actor })
        expect(body.dig("data", "auditEvents").map { it["action"] }).to eq(%w[spec.refused])
      end
    end

    it "answers the console's queries end to end" do
      run = recon_run
      owner = "ops-spec-#{uuid[0, 8]}"
      recon_exception(run_id: run[:id], amount_minor: 2_500_000_000, opened_at: Time.now - 7200, owner:)
      shop = uuid
      d = dispute(merchant_id: shop, status: "NEEDS_RESPONSE")
      cash = ledger_account
      merchant = ledger_account(owner_type: "merchant", purpose: "available")
      journal(reference_type: "dispute", reference_id: d[:id], entries: [[cash, 5_000], [merchant, -5_000]])

      body = gql(<<~GQL, { ref: "dispute:#{d[:id]}", id: d[:id], owner:, shop: })
        query($ref: String!, $id: ID!, $owner: String, $shop: ID!) {
          reconExceptions(owner: $owner) { amountMinor ageSeconds owner }
          reconSummary { byKind { kind count valueMinor } }
          disputes(openOnly: true, merchantId: $shop) { id open status amountMinor }
          dispute(id: $id) { stripeDisputeId events { kind } movements { kind } }
          customerTimeline(kind: MERCHANT, id: $shop, group: DISPUTES) { events { type id amountMinor status } nextCursor }
          ledgerLookup(query: $ref) { journals { balanced postings { amountMinor account { ownerType purpose } } } }
        }
      GQL

      expect(body["errors"]).to be_nil
      data = body["data"]
      expect(data["reconExceptions"]).to contain_exactly(include("amountMinor" => "2500000000", "owner" => owner))
      expect(data["reconExceptions"].first["ageSeconds"]).to be_between(7_100, 7_400)
      expect(data["disputes"]).to contain_exactly(include("id" => d[:id], "open" => true, "amountMinor" => "5000"))
      expect(data["dispute"]).to include("stripeDisputeId" => d[:stripe_dispute_id], "events" => [], "movements" => [])
      expect(data["customerTimeline"])
        .to eq("nextCursor" => nil, "events" => [{ "type" => "dispute", "id" => d[:id], "amountMinor" => "5000", "status" => "NEEDS_RESPONSE" }])
      expect(data["ledgerLookup"]["journals"].first).to include("balanced" => true)
    end
  end
end
