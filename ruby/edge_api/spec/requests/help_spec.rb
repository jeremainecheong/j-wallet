# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Help centre", type: :request do
  let(:desk) { instance_double(PB::HelpDeskService::Stub) }
  let(:conversation) do
    said = PB::HelpMessage.new(id: "m1", author: "STAFF", body: "Hello", created_at_unix: 1_800_000_000, internal: true,
                               staff_name: "Nadia")
    PB::HelpRequest.new(id: "r1", reference: "H-7K4PQ2", topic: "payment", state: "ANSWERED", messages: [said],
                        email: "ines@example.com", name: "Ines", address_confirmed: true, created_at_unix: 1_800_000_000,
                        customers: [PB::HelpCustomer.new(customer: PB::CustomerRef.new(kind: "buyer", id: "b1"), name: "Ines")])
  end

  around do |example|
    saved = ENV.fetch("OPS_API_TOKEN", nil)
    ENV["OPS_API_TOKEN"] = "ops-spec-token"
    example.run
  ensure
    ENV["OPS_API_TOKEN"] = saved
    ENV.delete("JWALLET_SHARED_DEMO")
  end

  before do
    Rails.cache.clear
    CoreClient.stub!(help_desk: desk)
  end

  def headers = { "Authorization" => "Bearer ops-spec-token", "X-Client-Ip" => "203.0.113.9", "X-Ops-Session" => "s1" }
  def send_json(path, **body) = post(path, params: body, headers:, as: :json)
  def ask = send_json("/help/requests", key: "k1", email: "ines@example.com", name: "Ines", topic: "payment", body: "Hi")

  it "passes a question on and answers with its reference" do
    allow(desk).to receive(:ask_for_help).and_return(PB::AskForHelpResponse.new(reference: "H-7K4PQ2"))
    ask
    expect([response.status, json]).to eq([201, { "reference" => "H-7K4PQ2" }])
    expect(desk).to have_received(:ask_for_help).with(
      PB::AskForHelpRequest.new(id: "k1", email: "ines@example.com", name: "Ines", topic: "payment", body: "Hi"), anything
    )
  end

  it "takes only so many questions from one place" do
    allow(desk).to receive(:ask_for_help).and_return(PB::AskForHelpResponse.new(reference: "H-7K4PQ2"))
    11.times { ask }
    expect([response.status, json.dig("error", "code")]).to eq([429, "TOO_MANY"])
  end

  it "shows the person their conversation without what only staff should see" do
    allow(desk).to receive_messages(open_help_link: conversation, reply_by_link: conversation)
    send_json("/help/link", secret: "s")
    expect(json.keys).to match_array(%w[reference topic state created_at messages])
    expect(json["messages"]).to eq([{ "id" => "m1", "author" => "STAFF", "body" => "Hello", "at" => "2027-01-15T08:00:00Z" }])
    send_json("/help/link/replies", secret: "s", key: "k2", body: "Thanks")
    expect(response).to have_http_status(:ok)
  end

  it "is for the web server only, and closed to writing in the shared demo" do
    post "/help/requests", params: { body: "Hi" }, as: :json
    expect(response).to have_http_status(:unauthorized)
    ENV["JWALLET_SHARED_DEMO"] = "1"
    ["/help/requests", "/help/link/replies", "/ops/help/r1/answers", "/ops/help/r1/close"].each do |path|
      send_json(path)
      expect([response.status, json.dig("error", "code")]).to eq([403, "SHARED_DEMO"])
    end
  end

  it "says what went wrong in words" do
    { GRPC::NotFound => 404, GRPC::ResourceExhausted => 429, GRPC::InvalidArgument => 422, GRPC::Unavailable => 503 }
      .each do |error, status|
      allow(desk).to receive(:open_help_link).and_raise(error.new("x"))
      send_json("/help/link", secret: "s")
      expect(response.status).to eq(status)
    end
  end

  describe "staff" do
    it "see the inbox and a conversation with everything in it" do
      allow(desk).to receive_messages(get_help_request: conversation, list_help_requests: PB::ListHelpRequestsResponse.new(
        requests: [conversation], next_cursor: "r1", open_count: 4
      ))
      get("/ops/help", headers:)
      expect(json).to include("next" => "r1", "open_count" => 4)
      get("/ops/help/r1", headers:)
      expect(json).to include("email" => "ines@example.com", "address_confirmed" => true,
                              "customers" => [{ "kind" => "buyer", "id" => "b1", "name" => "Ines" }])
      expect(json["messages"].first).to include("internal" => true, "staff_name" => "Nadia")
    end

    it "answer, note and close" do
      allow(desk).to receive_messages(answer_help_request: conversation, close_help_request: conversation)
      send_json("/ops/help/r1/answers", key: "k1", body: "Look", internal: true)
      expect(desk).to have_received(:answer_help_request).with(
        have_attributes(id: "k1", request_id: "r1", body: "Look", internal: true,
                        staff: have_attributes(session_token: "s1")), anything
      )
      send_json("/ops/help/r1/close")
      expect(response).to have_http_status(:ok)
    end

    it "are told when their role may not" do
      allow(desk).to receive(:close_help_request).and_raise(GRPC::PermissionDenied.new("no"))
      send_json("/ops/help/r1/close")
      expect([response.status, json.dig("error", "message")]).to eq([403, "Your role can read, but not answer."])
    end
  end
end
