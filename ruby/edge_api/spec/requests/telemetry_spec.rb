# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Request telemetry", type: :request do
  def requests(route) = Jwallet::Telemetry::Metrics::HTTP.values.select { |labels, _| labels[:route] == route }

  it "names a GraphQL request after the field it asked for" do
    post "/graphql", params: { query: "query Mine { nope: __typename }" }, as: :json
    post "/graphql", params: { query: "mutation { approveOrder { x } }" }, as: :json
    expect(requests("/graphql invalid")).not_to be_empty
    expect(requests("/graphql approveOrder")).not_to be_empty
  end

  it "names a REST request after its route, never its path" do
    get "/v1/orders/11111111-1111-4111-8111-111111111111"
    expect(requests("/v1/orders/:id")).not_to be_empty
    expect(Jwallet::Telemetry::Metrics::HTTP.values.keys.map { it[:route] }).not_to include(/1111/)
  end
end
