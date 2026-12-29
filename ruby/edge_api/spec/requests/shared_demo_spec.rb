# frozen_string_literal: true

require_relative "../graphql/support"

RSpec.describe SharedDemo, type: :request do
  around do |example|
    ENV["JWALLET_SHARED_DEMO"] = "1"
    example.run
  ensure
    ENV.delete("JWALLET_SHARED_DEMO")
  end

  before { sign_in_as(:owner) }

  def refused?
    [response.status, json.dig("error", "code"), json.dig("error", "message")] == [403, "shared_demo", described_class::MESSAGE]
  end

  # [verb, path pattern, "controller#action"] of everything that writes.
  def self.writes
    routes = Rails.application.routes.routes.select do |route|
      route.path.spec.to_s.start_with?("/v1/", "/app/", "/till", "/invoicing") && %w[POST PATCH PUT DELETE].include?(route.verb)
    end
    routes.map { [it.verb, it.path.spec.to_s.delete_suffix("(.:format)"), it.defaults.values_at(:controller, :action).join("#")] }
  end

  it "names only actions that exist" do
    expect(described_class::ACTIONS.keys - self.class.writes.map(&:last)).to be_empty
  end

  writes.each do |verb, path, action|
    next if described_class::ACTIONS.key?(action)

    it "refuses #{verb} #{path}" do
      public_send(verb.downcase, path.gsub(/:\w+/, "x"), headers: session_headers)
      expect(refused?).to be(true), response.body
    end
  end

  it "ends the visitor's own session but nobody else's" do
    allow(accounts_stub).to receive(:revoke_session).and_return(PB::AccountsEmpty.new)
    delete "/app/session", headers: session_headers
    expect(response).to have_http_status(:no_content)
    %w[all another].each do |id|
      delete "/app/sessions/#{id}", headers: session_headers
      expect(refused?).to be(true)
    end
  end

  it "shows a visitor only their own device" do
    sessions = %w[session-1 session-2].map { |id| PB::TeamSession.new(id:, ip: "203.0.113.9") }
    allow(accounts_stub).to receive(:list_sessions).and_return(PB::ListSessionsResponse.new(sessions:))
    get "/app/sessions", headers: session_headers
    expect(json["data"].map { it["id"] }).to eq(["session-1"])
  end

  describe "orders" do
    def create_order(amount: 1_250, **headers)
      post "/v1/orders", params: { amount:, currency: "usd", merchant_reference: "rude words", return_url: "https://evil.test" },
                         headers: session_headers(headers)
    end

    before { allow(orders_stub).to receive(:create_order).and_return(PB::CreateOrderResponse.new(order: grpc_order)) }

    it "keeps a visitor's words and links away from the next one" do
      create_order
      expect(response).to have_http_status(:ok)
      expect(orders_stub).to have_received(:create_order)
        .with(have_attributes(merchant_reference: described_class::REFERENCE, return_url: ""), anything)
    end

    it "keeps amounts small" do
      create_order(amount: described_class::MAX_AMOUNT + 1)
      expect([response.status, json.dig("error", "message")]).to eq([403, described_class::TOO_BIG])
      expect(orders_stub).not_to have_received(:create_order)
    end

    it "limits each visitor, not all of them together" do
      allow(AddressLimits).to receive(:allow?).and_call_original
      allow(AddressLimits).to receive(:allow?).with(:demo_moves, "203.0.113.7").and_return(false)
      ENV["OPS_API_TOKEN"] = "web-token"
      create_order("X-Web-Token" => "web-token", "X-Client-Ip" => "203.0.113.7")
      expect([response.status, json.dig("error", "code")]).to eq([429, "rate_limit"])
      create_order("X-Web-Token" => "web-token", "X-Client-Ip" => "203.0.113.8")
      expect(response).to have_http_status(:ok)
    ensure
      ENV.delete("OPS_API_TOKEN")
    end
  end

  it "gives a visitor's payment link fixed words and no way out of the site" do
    links = instance_double(PB::PaymentLinksService::Stub)
    CoreClient.stub!(payment_links: links)
    made = PB::PaymentLink.new(id: merchant_id, code: "k7m2xq9rtb", merchant_id:, title: described_class::LINK_TITLE,
                               pricing: :PAYMENT_LINK_PRICING_FIXED, amount: PB::Money.new(amount_minor: 900, currency: "USD"),
                               collected: PB::Money.new(currency: "USD"),
                               created_at: Google::Protobuf::Timestamp.new(seconds: 1_796_000_000))
    allow(links).to receive(:create_payment_link).and_return(PB::CreatePaymentLinkResponse.new(payment_link: made))
    post "/v1/payment_links", params: { title: "rude words", description: "more", amount: 900, currency: "usd",
                                        return_url: "https://evil.test" }, headers: session_headers
    expect(response).to have_http_status(:ok)
    expect(links).to have_received(:create_payment_link)
      .with(have_attributes(title: described_class::LINK_TITLE, description: "", return_url: ""), anything)
  end

  describe "the buyer's side" do
    include BuyerGraphqlHelpers

    it "takes no receipt address from a guest" do
      query = 'mutation { payAsGuest(input: { orderId: "o", stripePaymentMethodId: "pm_card_visa", idempotencyKey: "k", ' \
              'receiptEmail: "me@example.com" }) { errors { message } } }'
      expect(run_graphql(query, buyer_id: nil).dig("data", "payAsGuest", "errors", 0, "message")).to include("no receipts")
    end

    it "refuses every mutation that is not listed" do
      refused = Types::MutationType.fields.values.map(&:mutation).reject { described_class::MUTATIONS.key?(it.graphql_name) }
      expect(refused.map(&:graphql_name)).to include("StartSignIn", "DemoSignIn", "SignOutEverywhere", "SubmitBuyerProfile",
                                                     "RemovePaymentMethod", "SavePaymentMethod")
      refused.each do |mutation|
        context = GraphQL::Query.new(JwalletSchema, "{ __typename }", context: { address: "203.0.113.1" }).context
        expect do
          mutation.new(object: nil, context:, field: nil).ready?
        end.to raise_error(GraphQL::ExecutionError, described_class::MESSAGE)
      end
    end

    it "stores nobody's email address" do
      query = 'mutation { startSignIn(input: { email: "me@example.com" }) { signInId } }'
      expect(run_graphql(query, buyer_id: nil)["errors"].first)
        .to include("message" => described_class::MESSAGE, "extensions" => { "code" => "SHARED_DEMO" })
    end

    describe "asking for money" do
      def ask_for(email, total: "1000")
        query = "mutation($input: RequestMoneyInput!) { requestMoney(input: $input) { ask { id } errors { message } } }"
        input = { totalMinor: total, note: "rude words", idempotencyKey: "k", shares: [{ email:, amountMinor: total }] }
        run_graphql(query, variables: { "input" => input.deep_stringify_keys })
      end

      before do
        ask = PB::Ask.new(shares: [PB::AskShare.new(email: "maya@post.example")])
        allow(money_requests_stub).to receive_messages(list_asks: PB::ListAsksResponse.new(asks: [ask]),
                                                       list_incoming: PB::ListIncomingResponse.new,
                                                       create_ask: PB::AskResponse.new(ask: PB::Ask.new(id: "a-1")))
      end

      it "keeps the visitor's words out of the note" do
        expect(ask_for("maya@post.example").dig("data", "requestMoney", "errors")).to be_empty
        expect(money_requests_stub).to have_received(:create_ask).with(have_attributes(note: described_class::NOTE), anything)
      end

      it "only reaches people Ines already splits with" do
        expect(ask_for("me@example.com").dig("data", "requestMoney", "errors", 0, "message")).to eq(described_class::STRANGERS)
        expect(money_requests_stub).not_to have_received(:create_ask)
      end

      it "keeps amounts small" do
        expect(ask_for("maya@post.example", total: "50001")["errors"].first["message"]).to eq(described_class::TOO_BIG)
      end

      it "blocks nobody for the next visitor" do
        allow(money_requests_stub).to receive(:decline_money_request).and_return(PB::MoneyRequestResponse.new)
        run_graphql('mutation { declineMoneyRequest(input: { id: "r-1", block: true }) { errors { code } } }')
        expect(money_requests_stub).to have_received(:decline_money_request).with(have_attributes(block: false), anything)
      end
    end

    it "keeps top-ups small" do
      query = 'mutation { topUpWallet(input: { amountMinor: "100000", stripePaymentMethodId: "pm_card_visa", ' \
              'idempotencyKey: "k" }) { errors { message } } }'
      expect(run_graphql(query)["errors"].first["message"]).to eq(described_class::TOO_BIG)
    end
  end

  it "changes nothing elsewhere" do
    ENV.delete("JWALLET_SHARED_DEMO")
    expect(described_class.refusal({}, "anything", "203.0.113.1", amount: 10**9)).to be_nil
  end
end
