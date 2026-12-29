# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Operator sessions", type: :request do
  around do |example|
    saved = ENV.fetch("OPS_API_TOKEN", nil)
    ENV["OPS_API_TOKEN"] = "ops-spec-token"
    example.run
  ensure
    ENV["OPS_API_TOKEN"] = saved
  end

  let(:operators) { instance_double(PB::OperatorsService::Stub) }
  let(:web) { { "Authorization" => "Bearer ops-spec-token", "X-Client-Ip" => "203.0.113.9" } }
  let(:credentials) { { email: "ada@example.com", password: "pw", code: "123456" } }

  before { CoreClient.stub!(operators:) }

  it "signs in through core and returns the session once" do
    allow(operators).to receive(:sign_in_operator)
      .and_return(PB::SignInOperatorResponse.new(token: "ops_t", expires_at_unix: 1_800_000_000))
    post "/ops/session", params: credentials, headers: web, as: :json
    expect(response).to have_http_status(:created)
    expect(json).to eq("token" => "ops_t", "expires_at" => 1_800_000_000)
    expect(operators).to have_received(:sign_in_operator)
      .with(have_attributes(email: "ada@example.com", code: "123456", ip: "203.0.113.9"), any_args)
  end

  it "refuses callers other than the web server before asking core" do
    [nil, "Bearer wrong", "Bearer "].each do |auth|
      post "/ops/session", params: credentials, headers: { "Authorization" => auth }.compact, as: :json
      expect(response).to have_http_status(:unauthorized)
    end
  end

  it "refuses everyone while no web server token is configured" do
    ENV["OPS_API_TOKEN"] = ""
    post "/ops/session", params: credentials, headers: { "Authorization" => "Bearer " }, as: :json
    expect(response).to have_http_status(:unauthorized)
  end

  it "limits attempts per browser address" do
    allow(operators).to receive(:sign_in_operator).and_raise(GRPC::Unauthenticated.new("no"))
    OperatorSessionsController::ATTEMPTS_PER_ADDRESS.times { post "/ops/session", params: credentials, headers: web, as: :json }
    expect(response).to have_http_status(:unauthorized)
    post "/ops/session", params: credentials, headers: web, as: :json
    expect(response).to have_http_status(:too_many_requests)
    post "/ops/session", params: credentials, headers: web.merge("X-Client-Ip" => "203.0.113.10"), as: :json
    expect(response).to have_http_status(:unauthorized)
  end

  it "ends the session on sign-out" do
    allow(operators).to receive(:sign_out_operator).and_return(PB::SignOutOperatorResponse.new)
    delete "/ops/session", headers: web.merge("X-Ops-Session" => "ops_t")
    expect(response).to have_http_status(:no_content)
    expect(operators).to have_received(:sign_out_operator).with(have_attributes(token: "ops_t"), any_args)
  end
end
