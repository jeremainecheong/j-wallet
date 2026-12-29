# frozen_string_literal: true

RSpec.describe Overload do
  let(:served) { [200, {}, ["served"]] }

  def answer(path, waiting:, verb: "GET", body: "")
    app = ->(env) { env["rack.input"].read == body ? served : raise("the app must get the whole body") }
    described_class.new(app, max_waiting: 100, waiting: -> { waiting })
                   .call("PATH_INFO" => path, "REQUEST_METHOD" => verb, "rack.input" => StringIO.new(body))
  end

  def graphql(query, waiting:)
    answer("/graphql", verb: "POST", waiting:, body: JSON.generate({ query:, variables: { note: "mutation" } })).first
  end

  it "serves everybody while the queue is short, and outside Puma" do
    expect(answer("/v1/orders", waiting: 35)).to eq(served)
    expect(answer("/v1/orders", waiting: nil)).to eq(served)
  end

  it "turns requests away in the format each API uses, and says when to come back" do
    status, headers, body = answer("/v1/orders", verb: "POST", waiting: 101)
    expect([status, headers["retry-after"]]).to eq([503, "1"])
    expect(JSON.parse(body.first)["error"]).to include("type" => "api_error", "code" => "service_unavailable")

    status, headers, body = answer("/graphql", verb: "POST", waiting: 101)
    expect([status, JSON.parse(body.first).dig("errors", 0, "extensions", "code")]).to eq([503, "RETRY"])
    expect(headers["retry-after"].to_i).to be_between(1, 4)
  end

  it "stops people looking first, then opening a checkout, and paying last" do
    asks = ["query Wallet", "query Checkout", "mutation ApproveOrder"].map { "\n  #{it}($id: ID!) { x }" }
    statuses = [20, 40, 80, 120].map { |waiting| asks.map { |ask| graphql(ask, waiting:) } }
    expect(statuses).to eq([[200, 200, 200], [503, 200, 200], [503, 503, 200], [503, 503, 503]])
  end

  it "ranks the REST calls the same way" do
    calls = [["GET", "/v1/orders"], ["GET", "/v1/orders/1"], ["GET", "/till/sales/1"], ["GET", "/v1/payouts/1"],
             ["POST", "/till/sales"], ["POST", "/ops/graphql"]]
    kept = calls.select { |verb, path| answer(path, verb:, waiting: 40) == served }
    expect(kept.map(&:last)).to eq(%w[/v1/orders/1 /till/sales/1 /till/sales])
  end

  it "knows every query that stands between a buyer and paying by its name in web/graphql" do
    asked = Rails.root.glob("../../web/graphql/*.ts").flat_map { it.read.scan(/\bquery ([A-Z]\w+)/) }.flatten
    named = described_class::CHECKOUT_QUERY.source[/query\\ \(\?:(.*)\)\\b/m, 1].split("|").map(&:strip)
    expect(named - asked).to be_empty
  end

  it "counts what it turned away" do
    expect { answer("/v1/orders", waiting: 40) }.to change { described_class::TURNED_AWAY.get(labels: { kind: :look }) }.by(1)
  end

  it "still answers health checks, so a busy server is not restarted" do
    expect(answer("/up", waiting: 5_000)).to eq(served)
  end
end
