# frozen_string_literal: true

require "rack/test"

RSpec.describe Jwallet::Ops::GraphqlApp do
  include Rack::Test::Methods

  let(:token) { "spec-token" }
  let(:db) { nil }
  # Rack::Lint checks every response against the Rack spec (puma runs it in development).
  let(:app) { Rack::Lint.new(described_class.new(db:, token:)) }

  def gql(query, variables = {}, auth: "Bearer #{token}")
    header "Authorization", auth if auth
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
    let(:app) { Rack::Lint.new(described_class.new(db:, token: nil)) }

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

    it "answers the console's queries end to end" do
      run = recon_run
      owner = "ops-spec-#{uuid[0, 8]}"
      recon_exception(run_id: run[:id], amount_minor: 2_500_000_000, opened_at: Time.now - 7200, owner:)
      d = dispute
      cash = ledger_account
      merchant = ledger_account(owner_type: "merchant", purpose: "available")
      journal(reference_type: "dispute", reference_id: d[:id], entries: [[cash, 5_000], [merchant, -5_000]])

      body = gql(<<~GQL, { ref: "dispute:#{d[:id]}", id: d[:id], owner: })
        query($ref: String!, $id: ID!, $owner: String) {
          reconExceptions(owner: $owner) { amountMinor ageSeconds owner }
          reconSummary { byKind { kind count valueMinor } }
          disputes(openOnly: true) { id open status amountMinor }
          dispute(id: $id) { stripeDisputeId events { kind } movements { kind } }
          ledgerLookup(query: $ref) { journals { balanced postings { amountMinor account { ownerType purpose } } } }
        }
      GQL

      expect(body["errors"]).to be_nil
      data = body["data"]
      expect(data["reconExceptions"]).to contain_exactly(include("amountMinor" => "2500000000", "owner" => owner))
      expect(data["reconExceptions"].first["ageSeconds"]).to be_between(7_100, 7_400)
      expect(data["disputes"]).to include(include("id" => d[:id], "open" => true, "amountMinor" => "5000"))
      expect(data["dispute"]).to include("stripeDisputeId" => d[:stripe_dispute_id], "events" => [], "movements" => [])
      expect(data["ledgerLookup"]["journals"].first).to include("balanced" => true)
    end
  end
end
