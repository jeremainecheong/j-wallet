# frozen_string_literal: true

require "rails_helper"

# The ops API is tested in ruby/gems/jwallet-ops; this checks that edge_api
# mounts it behind the web server's token and a session that core vouches for.
RSpec.describe "Ops GraphQL", type: :request do
  around do |example|
    saved = ENV.fetch("OPS_API_TOKEN", nil)
    ENV["OPS_API_TOKEN"] = "ops-spec-token"
    example.run
  ensure
    ENV["OPS_API_TOKEN"] = saved
  end

  let(:query) { JSON.generate(query: "{ operator { email } }") }
  let(:json_type) { { "CONTENT_TYPE" => "application/json" } }
  let(:web) { json_type.merge("Authorization" => "Bearer ops-spec-token") }
  let(:operators) { instance_double(PB::OperatorsService::Stub) }

  before do
    CoreClient.stub!(operators:)
    allow(operators).to receive(:authenticate_operator) do |request, **|
      raise GRPC::Unauthenticated, "sign in to continue" unless request.token == "ops_live"

      PB::AuthenticateOperatorResponse.new(operator: PB::Operator.new(operator_id: "o", email: "ada@example.com", role: "VIEWER"))
    end
  end

  def ask(headers) = post("/ops/graphql", params: query, headers:)

  it "answers an operator with a live session" do
    ask(web.merge("X-Ops-Session" => "ops_live"))
    expect(response).to have_http_status(:ok)
    expect(json).to eq("data" => { "operator" => { "email" => "ada@example.com" } })
  end

  it "refuses the web server's token without a live session" do
    [web, web.merge("X-Ops-Session" => "ops_ended")].each do |headers|
      ask(headers)
      expect(response).to have_http_status(:unauthorized)
    end
  end

  it "refuses a session without the web server's token, and merchant API keys" do
    [json_type, auth_headers(json_type)].each do |headers|
      ask(headers.merge("X-Ops-Session" => "ops_live"))
      expect(response).to have_http_status(:unauthorized)
    end
    expect(operators).not_to have_received(:authenticate_operator)
  end

  it "lets no one in when core cannot check the session" do
    allow(operators).to receive(:authenticate_operator).and_raise(GRPC::Unavailable)
    ask(web.merge("X-Ops-Session" => "ops_live"))
    expect(response).to have_http_status(:unauthorized)
  end
end
