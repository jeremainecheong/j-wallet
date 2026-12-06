# frozen_string_literal: true

RSpec.describe "Order card payments", type: :request do
  let(:cards_stub) { instance_double(PB::CardPaymentsService::Stub) }
  let(:order) { grpc_order }
  let(:attempt_id) { "55555555-5555-4555-8555-555555555555" }

  def attempt(status = :CARD_PAYMENT_STATUS_PENDING, **extra)
    PB::CardPaymentAttempt.new(attempt_id:, kind: "ORDER", order_id: order.id, status:, capture_method: "manual",
                               amount: PB::Money.new(amount_minor: 2_000, currency: "USD"),
                               stripe_payment_method_id: "pm_card_visa", **extra)
  end

  before do
    CoreClient.stub!(card_payments: cards_stub)
    allow(orders_stub).to receive(:get_order).and_return(PB::GetOrderResponse.new(order:))
    allow(PaymentWorkflows).to receive_messages(start: true, signal: true)
  end

  describe "POST /v1/orders/:id/confirm" do
    it "starts a card payment in core, then its workflow" do
      allow(cards_stub).to receive(:start_card_payment).and_return(PB::StartCardPaymentResponse.new(attempt: attempt))

      post "/v1/orders/#{order.id}/confirm", params: { payment_method: "pm_card_visa" },
                                             headers: auth_headers("Idempotency-Key" => "c1")

      expect(response).to have_http_status(:ok)
      expect(json).to include("id" => attempt_id, "object" => "card_payment", "order" => order.id, "status" => "pending",
                              "amount" => 2_000, "currency" => "usd", "capture_method" => "manual")
      expect(cards_stub).to have_received(:start_card_payment) do |request, **|
        expect(request.idempotency.to_h).to eq(actor: "merchant:#{merchant_id}", key: "c1")
        expect(request.stripe_payment_method_id).to eq("pm_card_visa")
      end
      expect(PaymentWorkflows).to have_received(:start).with(attempt)
    end

    it "requires a payment method" do
      post "/v1/orders/#{order.id}/confirm", headers: auth_headers
      expect(json["error"]).to include("code" => "parameter_missing", "param" => "payment_method")
    end

    it "answers 503 when Temporal is unreachable after core committed, so the merchant retries with the same key" do
      allow(cards_stub).to receive(:start_card_payment).and_return(PB::StartCardPaymentResponse.new(attempt: attempt))
      allow(PaymentWorkflows).to receive(:start).and_raise(Temporalio::Error::RPCError.new("down", code: 14,
                                                                                                   raw_grpc_status: nil))
      post "/v1/orders/#{order.id}/confirm", params: { payment_method: "pm_card_visa" }, headers: auth_headers
      expect(response).to have_http_status(:service_unavailable)
    end
  end

  describe "POST /v1/orders/:id/capture" do
    it "records the capture in core, then signals the workflow" do
      allow(orders_stub).to receive(:capture_order)
        .and_return(PB::CaptureOrderResponse.new(payment_attempt_id: attempt_id, status: "CAPTURE_REQUESTED"))
      requested = attempt(:CARD_PAYMENT_STATUS_CAPTURE_REQUESTED)
      allow(cards_stub).to receive(:get_card_payment).and_return(PB::GetCardPaymentResponse.new(attempt: requested))

      post "/v1/orders/#{order.id}/capture", headers: auth_headers

      expect(json).to include("status" => "capture_requested")
      expect(PaymentWorkflows).to have_received(:signal).with(requested, :capture, {})
    end

    it "refuses to capture an order that is not authorized" do
      allow(orders_stub).to receive(:capture_order)
        .and_raise(GRPC::FailedPrecondition.new("attempt is PENDING", { "error-code" => "state_conflict" }))
      post "/v1/orders/#{order.id}/capture", headers: auth_headers
      expect(response).to have_http_status(:conflict)
      expect(PaymentWorkflows).not_to have_received(:signal)
    end
  end

  describe "POST /v1/orders/:id/void" do
    it "records the void in core, then signals cancel" do
      canceling = attempt(:CARD_PAYMENT_STATUS_CANCEL_REQUESTED)
      allow(cards_stub).to receive(:void_card_authorization).and_return(PB::VoidCardAuthorizationResponse.new(attempt: canceling))

      post "/v1/orders/#{order.id}/void", headers: auth_headers

      expect(json).to include("status" => "cancel_requested")
      expect(PaymentWorkflows).to have_received(:signal).with(canceling, :cancel, { "reason" => "requested_by_customer" })
    end
  end

  describe "GET /v1/orders/:id/card_payment" do
    it "returns the latest attempt, with the client secret only while 3-D Secure is pending" do
      waiting = attempt(:CARD_PAYMENT_STATUS_REQUIRES_ACTION, client_secret: "pi_1_secret", payment_intent_id: "pi_1")
      allow(cards_stub).to receive(:get_card_payment).and_return(PB::GetCardPaymentResponse.new(attempt: waiting))

      get "/v1/orders/#{order.id}/card_payment", headers: auth_headers

      expect(json).to include("status" => "requires_action", "payment_intent" => "pi_1", "client_secret" => "pi_1_secret")
      expect(cards_stub).to have_received(:get_card_payment) { |request, **| expect(request.order_id).to eq(order.id) }
    end

    it "hides another merchant's order" do
      allow(orders_stub).to receive(:get_order)
        .and_return(PB::GetOrderResponse.new(order: grpc_order(merchant: "44444444-4444-4444-8444-444444444444")))
      get "/v1/orders/#{order.id}/card_payment", headers: auth_headers
      expect(response).to have_http_status(:not_found)
    end
  end
end
