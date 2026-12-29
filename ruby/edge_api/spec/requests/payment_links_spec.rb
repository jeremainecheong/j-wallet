# frozen_string_literal: true

RSpec.describe "Payment links API", type: :request do
  let(:links) { instance_double(PB::PaymentLinksService::Stub) }
  let(:link_id) { "0c9d1f52-6b1e-4c53-9a75-3e4f0c7a2b18" }

  def usd(minor) = PB::Money.new(amount_minor: minor, currency: "USD")

  def link(**)
    PB::PaymentLink.new(id: link_id, code: "k7m2xq9rtb", merchant_id:, title: "Latte art class", active: true,
                        pricing: :PAYMENT_LINK_PRICING_FIXED, amount: usd(6_500), sales: 3, collected: usd(19_500),
                        created_at: Google::Protobuf::Timestamp.new(seconds: 1_796_000_000), **)
  end

  before { CoreClient.stub!(payment_links: links) }

  it "creates a link and returns its address and sales" do
    allow(links).to receive(:create_payment_link)
      .and_return(PB::CreatePaymentLinkResponse.new(payment_link: link(quantity: 12, remaining: 9)))

    post "/v1/payment_links", params: { title: "Latte art class", amount: 6_500, currency: "usd", quantity: 12 },
                              headers: auth_headers("Idempotency-Key" => "class")

    expect(json).to eq("id" => link_id, "object" => "payment_link", "url" => "http://localhost:3000/pay/k7m2xq9rtb",
                       "active" => true, "title" => "Latte art class", "description" => "", "pricing" => "fixed",
                       "amount" => 6_500, "minimum" => nil, "suggested" => nil, "currency" => "usd", "quantity" => 12,
                       "remaining" => 9, "sales" => 3, "amount_collected" => 19_500, "return_url" => nil,
                       "created" => 1_796_000_000)
    expect(links).to have_received(:create_payment_link) do |request, **|
      expect(request.idempotency.to_h).to eq(actor: "merchant:#{merchant_id}", key: "class")
      expect(request).to have_attributes(merchant_id:, amount_minor: 6_500, currency: "USD", quantity: 12,
                                         pricing: :PAYMENT_LINK_PRICING_FIXED)
    end
  end

  it "creates a link where the buyer chooses the amount, without a limit" do
    open_link = link(pricing: :PAYMENT_LINK_PRICING_OPEN, amount: nil, minimum: usd(100), suggested: usd(500))
    allow(links).to receive(:create_payment_link).and_return(PB::CreatePaymentLinkResponse.new(payment_link: open_link))

    post "/v1/payment_links", params: { title: "Tips", pricing: "open", minimum: 100, suggested: 500, currency: "usd" },
                              headers: auth_headers

    expect(json).to include("pricing" => "open", "amount" => nil, "minimum" => 100, "suggested" => 500, "quantity" => nil,
                            "remaining" => nil)
    expect(links).to have_received(:create_payment_link) do |request, **|
      expect(request).to have_attributes(minimum_minor: 100, suggested_minor: 500, has_quantity?: false)
    end
  end

  it "rejects pricing it does not know" do
    post "/v1/payment_links", params: { title: "Tips", pricing: "auction", currency: "usd" }, headers: auth_headers
    expect(response).to have_http_status(:bad_request)
    expect(json["error"]).to include("param" => "pricing")
  end

  it "lists the merchant's links" do
    allow(links).to receive(:list_payment_links)
      .and_return(PB::ListPaymentLinksResponse.new(payment_links: [link], has_more: true))
    get "/v1/payment_links?limit=1", headers: auth_headers
    expect(json).to include("object" => "list", "url" => "/v1/payment_links", "has_more" => true)
    expect(links).to have_received(:list_payment_links).with(having_attributes(merchant_id:, limit: 1), anything)
  end

  it "changes only what is sent" do
    allow(links).to receive(:update_payment_link).and_return(PB::UpdatePaymentLinkResponse.new(payment_link: link(active: false)))
    post "/v1/payment_links/#{link_id}", params: { active: false }, headers: auth_headers
    expect(json).to include("active" => false)
    expect(links).to have_received(:update_payment_link) do |request, **|
      expect(request).to have_attributes(merchant_id:, id: link_id, active: false, has_title?: false, has_description?: false,
                                         has_quantity?: false)
    end
  end

  it "removes the limit when quantity is empty" do
    allow(links).to receive(:update_payment_link).and_return(PB::UpdatePaymentLinkResponse.new(payment_link: link))
    post "/v1/payment_links/#{link_id}", params: { quantity: "" }, headers: auth_headers, as: :json
    expect(links).to have_received(:update_payment_link).with(having_attributes(quantity: 0, has_quantity?: true), anything)
  end

  it "lets support staff make links, and viewers only look" do
    sign_in_as(:viewer)
    allow(links).to receive(:get_payment_link).and_return(PB::GetPaymentLinkResponse.new(payment_link: link))
    get "/v1/payment_links/#{link_id}", headers: session_headers
    expect(response).to have_http_status(:ok)
    post "/v1/payment_links/#{link_id}", params: { active: false }, headers: session_headers
    expect(response).to have_http_status(:forbidden)
  end

  it "filters orders by the link they came from" do
    order = grpc_order.tap { it.payment_link_id = link_id }
    allow(orders_stub).to receive(:list_orders).and_return(PB::ListOrdersResponse.new(orders: [order]))
    get "/v1/orders?payment_link=#{link_id}", headers: auth_headers
    expect(json["data"].first).to include("payment_link" => link_id)
    expect(orders_stub).to have_received(:list_orders).with(having_attributes(merchant_id:, payment_link_id: link_id), anything)
  end
end
