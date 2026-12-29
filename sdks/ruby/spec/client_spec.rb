# frozen_string_literal: true

RSpec.describe JWallet::Client do
  subject(:jwallet) { described_class.new(api_key: "sk_test_1", base_url: "#{api.url}/") }

  let(:api) { FakeApi.new }

  after { api.stop }

  def failure(status, code, type: "invalid_request_error", **headers)
    { status:, headers:, body: { error: { type:, code:, message: "no", param: "amount", request_id: "req-1" } } }
  end

  it "sends the key, version and only the given parameters" do
    api.replies = [{ body: { id: "o1", checkout_url: "https://pay" } }]
    order = jwallet.orders.create(amount: 4200, currency: "usd", merchant_reference: "inv-1", idempotency_key: "inv-1")
    expect([order.id, order[:checkout_url]]).to eq(["o1", "https://pay"])
    request = api.seen.first
    expect([request.verb, request.url]).to eq(["POST", "/v1/orders"])
    expect(JSON.parse(request.body)).to eq("amount" => 4200, "currency" => "usd", "merchant_reference" => "inv-1")
    expect(request.headers).to include("authorization" => "Bearer sk_test_1", "jwallet-version" => "2026-12-06",
                                       "idempotency-key" => "inv-1")
  end

  it "builds queries and escapes ids" do
    jwallet.orders.list(limit: 5)
    jwallet.orders.retrieve("a/b?c")
    expect(api.seen.map(&:url)).to eq(["/v1/orders?limit=5", "/v1/orders/a%2Fb%3Fc"])
    expect { jwallet.orders.retrieve("") }.to raise_error(ArgumentError)
  end

  it "repeats a refused POST with the same idempotency key" do
    api.replies = [failure(503, "service_unavailable", type: "api_error"), { body: { id: "o1" } }]
    expect(jwallet.orders.create(amount: 1, currency: "usd").id).to eq("o1")
    expect(api.seen.map { |r| r.headers["idempotency-key"] }.uniq).to contain_exactly(a_string_matching(/\A\h{8}-/))
    expect(api.seen.length).to eq(2)
  end

  it "does not repeat a request the API refused" do
    api.replies = [failure(409, "order_not_payable")]
    expect { jwallet.orders.capture("o1") }.to raise_error(JWallet::ConflictError)
    expect(api.seen.length).to eq(1)
  end

  it "waits as long as Retry-After asks, then gives up" do
    api.replies = [failure(429, "rate_limit", type: "rate_limit_error", "retry-after": "1")]
    impatient = described_class.new(api_key: "k", base_url: api.url, max_retries: 1)
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    expect { impatient.balance.retrieve }.to raise_error(JWallet::RateLimitError)
    expect(Process.clock_gettime(Process::CLOCK_MONOTONIC) - started).to be >= 0.99
    expect(api.seen.length).to eq(2)
  end

  it "reports the idempotency key when no answer comes" do
    offline = described_class.new(api_key: "k", base_url: "http://127.0.0.1:1", max_retries: 0)
    expect { offline.orders.create(amount: 1, currency: "usd", idempotency_key: "inv-9") }
      .to raise_error(JWallet::ConnectionError) { |error| expect(error.idempotency_key).to eq("inv-9") }
  end

  it "maps errors to classes and keeps the details" do
    { failure(400, "parameter_invalid") => JWallet::InvalidRequestError,
      failure(401, "api_key_invalid", type: "authentication_error") => JWallet::AuthenticationError,
      failure(404, "resource_missing") => JWallet::NotFoundError,
      failure(400, "idempotency_key_reused", type: "idempotency_error") => JWallet::IdempotencyError }.each do |reply, kind|
      api.replies = [reply]
      expect { jwallet.orders.retrieve("x") }
        .to raise_error(kind) { |error| expect([error.param, error.request_id]).to eq(%w[amount req-1]) }
    end
  end

  it "copes with an answer that is not JSON, and never follows a redirect" do
    api.replies = [{ status: 404, raw: "<html>" }]
    expect { jwallet.orders.retrieve("x") }.to raise_error(JWallet::NotFoundError) { |e| expect(e.code).to eq("http_404") }
    api.replies = [{ status: 302, headers: { "location" => "/elsewhere" } }]
    expect { jwallet.orders.retrieve("x") }.to raise_error(JWallet::APIError)
    expect(api.seen.length).to eq(2)
  end

  it "walks every page" do
    api.replies = [{ body: { data: [{ id: "a" }, { id: "b" }], has_more: true } },
                   { body: { data: [{ id: "c" }], has_more: false } }]
    expect(jwallet.orders.list_all(limit: 2).map(&:id)).to eq(%w[a b c])
    expect(api.seen.map(&:url)).to eq(["/v1/orders?limit=2", "/v1/orders?limit=2&starting_after=b"])
  end

  it "has a method for every operation in the API description" do
    spec = JSON.parse(File.read(File.join(__dir__, "../../../web/public/openapi.json")))
    calls = spec["paths"].values.flat_map(&:values).map { |operation| operation["x-sdk"].values_at("resource", "method") }
    expect(calls.reject { |resource, method| jwallet.public_send(resource).respond_to?(method) }).to eq([])
  end

  it "needs an API key" do
    saved = ENV.delete("JWALLET_API_KEY")
    expect { described_class.new }.to raise_error(JWallet::Error, /API key/)
  ensure
    ENV["JWALLET_API_KEY"] = saved
  end
end
