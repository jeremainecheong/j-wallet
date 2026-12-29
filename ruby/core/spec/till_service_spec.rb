# frozen_string_literal: true

require "jwallet/core/till_service"

RSpec.describe Jwallet::Core::TillService, :db do
  subject(:service) { described_class.new(db:) }

  let(:merchant) { new_merchant }
  let(:latte) { Catalog.save(db, merchant_id: merchant, name: "Oat flat white", price: 525) }

  def v1 = Jwallet::Core::V1

  def create
    lines = [v1::TillSaleLine.new(item_id: latte[:id], quantity: 1)]
    idempotency = v1::IdempotencyContext.new(actor: "spec", key: SecureRandom.uuid)
    service.create_till_sale(v1::CreateTillSaleRequest.new(idempotency:, merchant_id: merchant, lines:, subtotal_minor: 525),
                             nil)
  end

  it "tells the till the number at once, and the customer only after paying" do
    sale = create
    expect(sale).to have_attributes(status: :TILL_SALE_STATUS_WAITING, confirmation: match(/\A\d{4}\z/),
                                    total: v1::Money.new(amount_minor: 525, currency: "USD"))
    look = -> { service.resolve_till_sale(v1::ResolveTillSaleRequest.new(code: sale.code), nil) }
    expect(look.call).to have_attributes(confirmation: "", merchant_name: "Spec Shop", taken_by: "")
    order = service.open_till_order(v1::OpenTillOrderRequest.new(code: sale.code, total_minor: 525), nil).order
    Payments.pay_with_wallet(db, actor: "spec", key: SecureRandom.uuid, order_id: order.id, wallet_id: new_wallet(balance: 1_000))
    expect(look.call).to have_attributes(status: :TILL_SALE_STATUS_PAID, confirmation: sale.confirmation, paid_with: "BALANCE")
  end

  it "answers with codes edge_api can act on" do
    sale = create
    service.cancel_till_sale(v1::CancelTillSaleRequest.new(merchant_id: merchant, id: sale.id), nil)
    expect { service.open_till_order(v1::OpenTillOrderRequest.new(code: sale.code, total_minor: 525), nil) }
      .to raise_error(GRPC::FailedPrecondition) { expect(it.metadata["error-code"]).to eq("till_sale_cancelled") }
    expect { service.resolve_till_sale(v1::ResolveTillSaleRequest.new(code: "nope"), nil) }.to raise_error(GRPC::NotFound)
  end

  it "hands a photo back as it came" do
    image = "RIFF\x00\x00\x00\x00WEBP\xFF".b
    id = service.add_product_photo(v1::AddProductPhotoRequest.new(merchant_id: merchant, image:), nil).photo_id
    expect(service.get_product_photo(v1::GetProductPhotoRequest.new(id:), nil)).to have_attributes(type: "image/webp", image:)
  end

  it "keeps the shop's items and settings" do
    item = service.save_till_item(v1::SaveTillItemRequest.new(merchant_id: merchant, name: "Tea", price_minor: 300), nil)
    till = service.set_till_tips(v1::SetTillTipsRequest.new(merchant_id: merchant, tips: true), nil)
    expect(till).to have_attributes(tips: true, currency: "USD", items: [item])
    expect(service.archive_till_item(v1::ArchiveTillItemRequest.new(merchant_id: merchant, id: item.id),
                                     nil).archived).to be(true)
  end

  it "adds up a day" do
    stamp = ->(time) { Google::Protobuf::Timestamp.new(seconds: time.to_i) }
    now = Time.now
    day = service.get_till_day(v1::GetTillDayRequest.new(merchant_id: merchant, from: stamp[now - 60], to: stamp[now + 60]),
                               nil)
    expect(day).to have_attributes(sales: 0, taken: v1::Money.new(currency: "USD"), hours: [0])
  end
end
