# frozen_string_literal: true

require "jwallet/core/payment_links_service"

RSpec.describe Jwallet::Core::PaymentLinksService, :db do
  subject(:links) { described_class.new(db:) }

  let(:merchant_id) { new_merchant }

  def v1 = Jwallet::Core::V1
  def idem = v1::IdempotencyContext.new(actor: "spec", key: SecureRandom.uuid)
  def money(amount) = v1::Money.new(amount_minor: amount, currency: "USD")

  def create(**)
    request = v1::CreatePaymentLinkRequest.new(idempotency: idem, merchant_id:, title: "Bread class", currency: "USD",
                                               pricing: :PAYMENT_LINK_PRICING_FIXED, amount_minor: 4_500, **)
    links.create_payment_link(request, nil).payment_link
  end

  def open_order(link, amount)
    request = v1::OpenPaymentLinkOrderRequest.new(idempotency: idem, code: link.code, amount_minor: amount)
    links.open_payment_link_order(request, nil).order
  end

  it "creates, reads, lists and changes a link" do
    link = create(quantity: 12)
    expect(link).to have_attributes(title: "Bread class", amount: money(4_500), minimum: nil, quantity: 12, remaining: 12,
                                    active: true, sales: 0, collected: money(0))
    expect(links.get_payment_link(v1::GetPaymentLinkRequest.new(merchant_id:, id: link.id), nil).payment_link).to eq(link)
    expect(links.list_payment_links(v1::ListPaymentLinksRequest.new(merchant_id:), nil).payment_links.to_a).to eq([link])

    closed = links.update_payment_link(v1::UpdatePaymentLinkRequest.new(merchant_id:, id: link.id, active: false), nil)
    expect(closed.payment_link).to have_attributes(active: false, title: "Bread class", quantity: 12)
    unlimited = links.update_payment_link(v1::UpdatePaymentLinkRequest.new(merchant_id:, id: link.id, quantity: 0), nil)
    expect(unlimited.payment_link.has_quantity?).to be(false)
  end

  it "shows a buyer the shop and the price, and never the sales" do
    link = create
    order = open_order(link, 4_500)
    Payments.pay_with_wallet(db, actor: "spec", key: SecureRandom.uuid, order_id: order.id, wallet_id: new_wallet(balance: 5_000))
    seen = links.resolve_payment_link(v1::ResolvePaymentLinkRequest.new(code: link.code), nil).payment_link
    expect(seen).to have_attributes(merchant_name: "Spec Shop", amount: money(4_500), sales: 0, collected: nil,
                                    availability: :PAYMENT_LINK_AVAILABILITY_OPEN)
    own = links.get_payment_link(v1::GetPaymentLinkRequest.new(merchant_id:, id: link.id), nil).payment_link
    expect(own).to have_attributes(sales: 1, collected: money(4_500))
  end

  it "answers with codes edge_api can act on" do
    expect { links.resolve_payment_link(v1::ResolvePaymentLinkRequest.new(code: "nope"), nil) }.to raise_error(GRPC::NotFound)
    link = create(quantity: 1)
    expect { open_order(link, 1) }.to raise_error(GRPC::InvalidArgument)
    PaymentLinks::TABLE.then { db[it].where(id: link.id).update(taken: 1) }
    expect { open_order(link, 4_500) }.to raise_error(GRPC::FailedPrecondition) { expect(it.metadata["error-code"]).to eq("sold_out") }
  end
end
