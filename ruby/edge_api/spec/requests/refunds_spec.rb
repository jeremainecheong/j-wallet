# frozen_string_literal: true

RSpec.describe "Refunds API", type: :request do
  let(:refunds_stub) { instance_double(PB::RefundsService::Stub) }
  let(:payment_id) { "66666666-6666-4666-8666-666666666666" }
  let(:refund_id) { "77777777-7777-4777-8777-777777777777" }
  let(:paid_order) do
    grpc_order(status: :ORDER_STATUS_COMPLETED).tap { it.payment_id = payment_id }
  end

  def refund(type: "CARD", status: :REFUND_STATUS_PENDING, merchant: merchant_id, amount: 500)
    PB::Refund.new(id: refund_id, payment_id:, order_id: paid_order.id, status:, reason: "requested_by_customer",
                   amount: PB::Money.new(amount_minor: amount, currency: "USD"), merchant_id: merchant,
                   stripe_payment_intent_id: type == "CARD" ? "pi_1" : "", payment_type: type)
  end

  before do
    CoreClient.stub!(refunds: refunds_stub)
    allow(orders_stub).to receive(:get_order).and_return(PB::GetOrderResponse.new(order: paid_order))
    allow(RefundWorkflows).to receive(:start).and_return(true)
  end

  describe "POST /v1/orders/:order_id/refunds" do
    it "refunds the order's payment in core and starts RefundWorkflow for a pending card refund" do
      allow(refunds_stub).to receive(:create_refund).and_return(PB::CreateRefundResponse.new(refund: refund))

      post "/v1/orders/#{paid_order.id}/refunds", params: { amount: 500, reason: "requested_by_customer" },
                                                  headers: auth_headers("Idempotency-Key" => "r1")

      expect(response).to have_http_status(:ok)
      expect(json).to include("id" => refund_id, "object" => "refund", "order" => paid_order.id, "payment" => payment_id,
                              "amount" => 500, "currency" => "usd", "status" => "pending")
      expect(refunds_stub).to have_received(:create_refund) do |request, **|
        expect(request.idempotency.to_h).to eq(actor: "merchant:#{merchant_id}", key: "r1")
        expect(request.order_id).to eq(paid_order.id)
        expect(request.amount.to_h).to eq(amount_minor: 500, currency: "USD")
      end
      expect(RefundWorkflows).to have_received(:start).with(refund)
    end

    it "refunds the remainder when no amount is given, and starts nothing for a wallet refund" do
      wallet = refund(type: "WALLET", status: :REFUND_STATUS_SUCCEEDED)
      allow(refunds_stub).to receive(:create_refund).and_return(PB::CreateRefundResponse.new(refund: wallet))

      post "/v1/orders/#{paid_order.id}/refunds", headers: auth_headers

      expect(json["status"]).to eq("succeeded")
      expect(refunds_stub).to have_received(:create_refund) { |request, **| expect(request.amount).to be_nil }
      expect(RefundWorkflows).not_to have_received(:start)
    end

    it "returns both refunds when a split order's refund spans its card and wallet legs" do
      wallet_refund_id = "66666666-6666-4666-8666-666666666666"
      card = refund(amount: 2_600)
      wallet = refund(type: "WALLET", status: :REFUND_STATUS_SUCCEEDED, amount: 400).tap { it.id = wallet_refund_id }
      created = PB::CreateRefundResponse.new(refund: card, refunds: [card, wallet])
      allow(refunds_stub).to receive(:create_refund).and_return(created)

      post "/v1/orders/#{paid_order.id}/refunds", params: { amount: 3_000 }, headers: auth_headers

      expect(json).to include("id" => refund_id, "amount" => 2_600, "status" => "pending")
      expect(json["related_refunds"])
        .to contain_exactly(include("id" => wallet_refund_id, "amount" => 400, "status" => "succeeded"))
      expect(RefundWorkflows).to have_received(:start).once.with(card)
    end

    it "refuses an order with no captured payment" do
      allow(orders_stub).to receive(:get_order).and_return(PB::GetOrderResponse.new(order: grpc_order))
      post "/v1/orders/#{paid_order.id}/refunds", headers: auth_headers
      expect(response).to have_http_status(:conflict)
      expect(json["error"]["code"]).to eq("order_not_refundable")
    end

    it "passes core's refusal through, for example more than what remains" do
      allow(refunds_stub).to receive(:create_refund)
        .and_raise(GRPC::InvalidArgument.new("amount exceeds what remains", { "error-code" => "parameter_invalid" }))
      post "/v1/orders/#{paid_order.id}/refunds", params: { amount: 99_999 }, headers: auth_headers
      expect(response).to have_http_status(:bad_request)
      expect(json["error"]).to include("code" => "parameter_invalid", "param" => "amount")
      expect(RefundWorkflows).not_to have_received(:start)
    end
  end

  describe "GET /v1/orders/:order_id/refunds" do
    it "lists the order's refunds across its payments and what remains" do
      allow(refunds_stub).to receive(:list_refunds).and_return(
        PB::ListRefundsResponse.new(refunds: [refund], remaining: PB::Money.new(amount_minor: 1_500, currency: "USD"))
      )
      get "/v1/orders/#{paid_order.id}/refunds", headers: auth_headers
      expect(json).to include("object" => "list", "remaining" => 1_500, "has_more" => false)
      expect(json["data"].map { it["id"] }).to eq([refund_id])
      expect(refunds_stub).to have_received(:list_refunds) { |request, **| expect(request.order_id).to eq(paid_order.id) }
    end
  end

  describe "GET /v1/refunds/:id" do
    it "returns the merchant's refund" do
      failed = refund(status: :REFUND_STATUS_FAILED)
      allow(refunds_stub).to receive(:get_refund).and_return(PB::GetRefundResponse.new(refund: failed))
      get "/v1/refunds/#{refund_id}", headers: auth_headers
      expect(json).to include("status" => "failed")
    end

    it "hides another merchant's refund" do
      other = refund(merchant: "44444444-4444-4444-8444-444444444444")
      allow(refunds_stub).to receive(:get_refund).and_return(PB::GetRefundResponse.new(refund: other))
      get "/v1/refunds/#{refund_id}", headers: auth_headers
      expect(response).to have_http_status(:not_found)
    end
  end
end
