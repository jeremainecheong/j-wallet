# frozen_string_literal: true

require "rails_helper"

# The ops API is tested in ruby/gems/jwallet-ops; this checks that edge_api
# mounts it behind its own token and leaves merchant API keys out of it.
RSpec.describe "Ops GraphQL", type: :request do
  around do |example|
    saved = ENV.fetch("OPS_API_TOKEN", nil)
    ENV["OPS_API_TOKEN"] = "ops-spec-token"
    example.run
  ensure
    ENV["OPS_API_TOKEN"] = saved
  end

  let(:query) { JSON.generate(query: "{ __typename }") }
  let(:json_type) { { "CONTENT_TYPE" => "application/json" } }

  it "answers with the ops token" do
    post "/ops/graphql", params: query, headers: json_type.merge("Authorization" => "Bearer ops-spec-token")
    expect(response).to have_http_status(:ok)
    expect(json).to eq("data" => { "__typename" => "Query" })
  end

  it "refuses a merchant API key or no token" do
    post "/ops/graphql", params: query, headers: auth_headers(json_type)
    expect(response).to have_http_status(:unauthorized)
    post "/ops/graphql", params: query, headers: json_type
    expect(response).to have_http_status(:unauthorized)
  end
end
