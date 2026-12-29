# frozen_string_literal: true

RSpec.describe Overload do
  let(:served) { [200, {}, ["served"]] }

  def answer(path, waiting:)
    described_class.new(->(_env) { served }, max_waiting: 100, waiting: -> { waiting }).call("PATH_INFO" => path)
  end

  it "serves everybody while the queue is short, and outside Puma" do
    expect(answer("/v1/orders", waiting: 100)).to eq(served)
    expect(answer("/v1/orders", waiting: nil)).to eq(served)
  end

  it "turns requests away in the format each API uses, and says when to come back" do
    status, headers, body = answer("/v1/orders", waiting: 101)
    expect([status, headers["retry-after"]]).to eq([503, "1"])
    expect(JSON.parse(body.first)["error"]).to include("type" => "api_error", "code" => "service_unavailable")

    status, _, body = answer("/graphql", waiting: 101)
    expect([status, JSON.parse(body.first).dig("errors", 0, "extensions", "code")]).to eq([503, "RETRY"])
  end

  it "still answers health checks, so a busy server is not restarted" do
    expect(answer("/up", waiting: 5_000)).to eq(served)
  end
end
