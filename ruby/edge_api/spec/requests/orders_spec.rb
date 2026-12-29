# frozen_string_literal: true

RSpec.describe "Orders API", type: :request do
  describe "authentication" do
    it "requires an API key" do
      get "/v1/orders/x"
      expect(response).to have_http_status(:unauthorized)
      expect(json["error"]).to include("type" => "authentication_error", "code" => "api_key_missing",
                                       "request_id" => response.headers["X-Request-Id"])
    end

    it "rejects an unknown key" do
      get "/v1/orders/x", headers: { "Authorization" => "Bearer sk_test_wrong" }
      expect(response).to have_http_status(:unauthorized)
      expect(json["error"]["code"]).to eq("api_key_invalid")
    end

    it "accepts the key as the basic-auth username and caches the lookup" do
      allow(orders_stub).to receive(:get_order).and_return(PB::GetOrderResponse.new(order: grpc_order))
      basic = { "Authorization" => ActionController::HttpAuthentication::Basic.encode_credentials(secret, "") }
      2.times { get "/v1/orders/22222222-2222-4222-8222-222222222222", headers: basic }
      expect(response).to have_http_status(:ok)
      expect(merchants_stub).to have_received(:authenticate_api_key).once
    end
  end

  describe "an order that was refunded" do
    it "keeps its status and says how much went back" do
      { 0 => false, 500 => false, 2_000 => true }.each do |refunded_minor, whole|
        order = grpc_order.tap { it.refunded_minor = refunded_minor }
        order.status = :ORDER_STATUS_COMPLETED
        allow(orders_stub).to receive(:get_order).and_return(PB::GetOrderResponse.new(order:))
        get "/v1/orders/#{order.id}", headers: auth_headers
        expect(json).to include("status" => "completed", "amount_refunded" => refunded_minor, "refunded" => whole)
      end
    end
  end

  describe "POST /v1/orders" do
    let(:params) { { amount: 2_000, currency: "usd", intent: "capture", merchant_reference: "inv-7" } }

    it "creates an order through core with the merchant-scoped Idempotency-Key" do
      allow(orders_stub).to receive(:create_order).and_return(PB::CreateOrderResponse.new(order: grpc_order))

      post "/v1/orders", params:, headers: auth_headers("Idempotency-Key" => "order-inv-7")

      expect(response).to have_http_status(:ok)
      expect(json).to eq("id" => "22222222-2222-4222-8222-222222222222", "object" => "order", "amount" => 2_000,
                         "currency" => "usd", "intent" => "capture", "status" => "created",
                         "merchant_reference" => "inv-7", "created" => 1_796_000_000, "payment" => nil,
                         "amount_refunded" => 0, "refunded" => false,
                         "checkout_url" => "http://localhost:3000/checkout/22222222-2222-4222-8222-222222222222",
                         "return_url" => nil, "payment_link" => nil, "discount" => nil,
                         "invoice" => nil)
      expect(response.headers["JWallet-Version"]).to eq(ApiVersion::LATEST)
      expect(orders_stub).to have_received(:create_order) do |request, **|
        expect(request.idempotency.to_h).to eq(actor: "merchant:#{merchant_id}", key: "order-inv-7")
        expect(request.merchant_id).to eq(merchant_id)
        expect(request.amount.to_h).to eq(amount_minor: 2_000, currency: "USD")
        expect(request.intent).to eq(:ORDER_INTENT_CAPTURE)
      end
    end

    it "passes return_url to core and returns it" do
      order = grpc_order.tap { it.return_url = "https://shop.example/thanks" }
      allow(orders_stub).to receive(:create_order).and_return(PB::CreateOrderResponse.new(order:))
      post "/v1/orders", params: params.merge(return_url: "https://shop.example/thanks"), headers: auth_headers
      expect(json["return_url"]).to eq("https://shop.example/thanks")
      expect(orders_stub).to have_received(:create_order) { |request, **| expect(request.return_url).to eq("https://shop.example/thanks") }
    end

    it "accepts JSON bodies and generates a key when none is given" do
      allow(orders_stub).to receive(:create_order).and_return(PB::CreateOrderResponse.new(order: grpc_order))
      post "/v1/orders", params: params.to_json, headers: auth_headers("Content-Type" => "application/json")
      expect(response).to have_http_status(:ok)
      expect(orders_stub).to have_received(:create_order) { |request, **| expect(request.idempotency.key).to match(/\A\h{8}-/) }
    end

    it "validates parameters before calling core" do
      allow(orders_stub).to receive(:create_order)
      post "/v1/orders", params: params.merge(amount: "12.5"), headers: auth_headers
      expect(json["error"]).to include("code" => "parameter_invalid", "param" => "amount")
      post "/v1/orders", params: params.except(:currency), headers: auth_headers
      expect(json["error"]).to include("code" => "parameter_missing", "param" => "currency")
      post "/v1/orders", params: params.merge(intent: "sale"), headers: auth_headers
      expect(json["error"]).to include("param" => "intent")
      post "/v1/orders", params:, headers: auth_headers("Idempotency-Key" => "k" * 256)
      expect(json["error"]).to include("type" => "idempotency_error")
      expect(response).to have_http_status(:bad_request)
      expect(orders_stub).not_to have_received(:create_order)
    end

    it "reports a reused Idempotency-Key as an idempotency_error" do
      allow(orders_stub).to receive(:create_order)
        .and_raise(GRPC::InvalidArgument.new("idempotency key was already used with different parameters",
                                             { "error-code" => "idempotency_key_reused" }))
      post "/v1/orders", params:, headers: auth_headers("Idempotency-Key" => "k1")
      expect(response).to have_http_status(:bad_request)
      expect(json["error"]).to include("type" => "idempotency_error", "code" => "idempotency_key_reused")
    end

    it "says a timed-out call may have taken effect and should be retried with the same key" do
      allow(orders_stub).to receive(:create_order).and_raise(GRPC::DeadlineExceeded)
      post "/v1/orders", params:, headers: auth_headers
      expect(response).to have_http_status(:service_unavailable)
      expect(json["error"]["message"]).to include("same Idempotency-Key")
    end
  end

  describe "GET /v1/orders/:id" do
    it "returns the merchant's order" do
      completed = grpc_order(status: :ORDER_STATUS_COMPLETED)
      allow(orders_stub).to receive(:get_order).and_return(PB::GetOrderResponse.new(order: completed))
      get "/v1/orders/22222222-2222-4222-8222-222222222222", headers: auth_headers
      expect(json).to include("status" => "completed")
    end

    it "hides another merchant's order as missing" do
      other = grpc_order(merchant: "44444444-4444-4444-8444-444444444444")
      allow(orders_stub).to receive(:get_order).and_return(PB::GetOrderResponse.new(order: other))
      get "/v1/orders/#{other.id}", headers: auth_headers
      expect(response).to have_http_status(:not_found)
      expect(json["error"]["code"]).to eq("resource_missing")
    end

    it "maps core's NOT_FOUND to 404" do
      allow(orders_stub).to receive(:get_order).and_raise(GRPC::NotFound.new("order x not found",
                                                                             { "error-code" => "resource_missing" }))
      get "/v1/orders/x", headers: auth_headers
      expect(response).to have_http_status(:not_found)
    end
  end

  describe "GET /v1/orders" do
    it "lists orders with cursor pagination" do
      allow(orders_stub).to receive(:list_orders).and_return(PB::ListOrdersResponse.new(orders: [grpc_order], has_more: true))
      get "/v1/orders", params: { limit: 1, starting_after: "abc" }, headers: auth_headers
      expect(json).to include("object" => "list", "url" => "/v1/orders", "has_more" => true)
      expect(json["data"].first["id"]).to eq(grpc_order.id)
      expect(orders_stub).to have_received(:list_orders) do |request, **|
        expect(request.to_h).to eq(merchant_id:, limit: 1, starting_after: "abc")
      end
    end
  end

  describe "pages" do
    it "refuses limits outside 1 to 100 without calling core" do
      allow(orders_stub).to receive(:list_orders)
      %w[0 101 ten].each do |limit|
        get "/v1/orders", params: { limit: }, headers: auth_headers
        expect(response).to have_http_status(:bad_request)
        expect(json["error"]).to include("code" => "parameter_invalid", "param" => "limit")
      end
      expect(orders_stub).not_to have_received(:list_orders)
    end

    it "answers the same way for a cursor that is missing and one that is another merchant's" do
      [GRPC::NotFound.new("order x not found"), GRPC::InvalidArgument.new("not this merchant's")].each do |refusal|
        allow(orders_stub).to receive(:list_orders).and_raise(refusal)
        get "/v1/orders", params: { starting_after: "x" }, headers: auth_headers
        expect(response).to have_http_status(:bad_request)
        expect(json["error"]).to include("param" => "starting_after",
                                         "message" => "starting_after must be the id of an object in this list")
      end
    end
  end

  # These answers are not tied to one operation, so the contract check is off.
  describe "requests no controller can serve", :off_contract do
    it "answers an unknown path or method with the API's error shape, key or no key" do
      get "/v1/nope"
      expect(response).to have_http_status(:not_found)
      expect(json["error"]).to include("type" => "invalid_request_error", "code" => "route_not_found")
      delete "/v1/orders", headers: auth_headers
      expect(json["error"]["message"]).to start_with("DELETE /v1/orders")
    end

    it "answers a body that does not parse with body_invalid" do
      post "/v1/orders", params: "{bad", headers: auth_headers("Content-Type" => "application/json")
      expect(response).to have_http_status(:bad_request)
      expect(json["error"]).to include("code" => "body_invalid", "request_id" => response.headers["X-Request-Id"])
    end
  end

  describe "versions and rate limits" do
    it "rejects an unknown version" do
      get "/v1/orders", headers: auth_headers("JWallet-Version" => "2020-01-01")
      expect(response).to have_http_status(:bad_request)
      expect(json["error"]["code"]).to eq("api_version_invalid")
    end

    it "limits each merchant's requests per second" do
      allow(orders_stub).to receive(:list_orders).and_return(PB::ListOrdersResponse.new)
      limit = Integer(ENV.fetch("RATE_LIMIT_PER_SECOND", "25"))
      statuses = Array.new(limit + 1) do
        get "/v1/orders", headers: auth_headers
        response.status
      end
      expect(statuses.last).to eq(429)
      expect(json["error"]["type"]).to eq("rate_limit_error")
      expect(response.headers["Retry-After"]).to eq("1")
    end
  end
end
