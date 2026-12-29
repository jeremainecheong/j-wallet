# frozen_string_literal: true

require "jwallet/core/tax_service"
require "jwallet/core/till_service"
require "jwallet/core/orders_service"

# Tax from the shop's settings to the lines an order keeps, through every way of selling.
RSpec.describe "Sales tax on orders", :db do # rubocop:disable RSpec/DescribeClass -- what several packs do together
  let(:merchant_id) { new_merchant }
  let(:merchant) { Merchants.find!(db, merchant_id) }

  def v1 = Jwallet::Core::V1
  def rate(name: "Sales tax", percent_ppm: 80_000) = Tax.save_rate(db, merchant_id:, name:, percent_ppm:)[:id]
  def inclusive! = Tax.update(db, merchant_id:, default_rate_id: merchant[:tax_rate_id], inclusive: true, number: "M-1")
  def lines(order_id) = Orders.lines(db, order_id).map { it.slice(:kind, :name, :quantity, :amount, :tax, :tax_ppm) }

  it "writes nothing for a plain order at a shop without tax" do
    expect(Orders.lines(db, new_order(merchant_id, 1_000))).to eq([])
  end

  it "finds the tax inside an amount, whatever the shop's prices do" do
    rate
    order_id = new_order(merchant_id, 1_080)
    expect(lines(order_id)).to eq([{ kind: "AMOUNT", name: "", quantity: 1, amount: 1_080, tax: 80, tax_ppm: 80_000 }])
    Tax.save_rate(db, merchant_id:, id: Merchants.find!(db, merchant_id)[:tax_rate_id], name: "Sales tax", percent_ppm: 100_000)
    expect(lines(order_id).first[:tax]).to eq(80)
    order = Jwallet::Core::OrdersService.new(db:).get_order(v1::GetOrderRequest.new(id: order_id), nil).order
    expect(order.taxes.to_a).to eq([v1::TaxAmount.new(name: "Sales tax", percent_ppm: 80_000, amount_minor: 80)])
  end

  it "keeps lines quoted by whoever sells, only if they add up" do
    food = rate(name: "Food", percent_ppm: 20_000)
    asked = [{ name: "Soup", quantity: 2, amount: 1_000, tax_rate_id: food, detail: "Large" },
             { kind: "SHIPPING", name: "Delivery", quantity: 1, amount: 500, tax_rate_id: Tax::UNTAXED }]
    quote = Tax.quote(db, merchant: Merchants.find!(db, merchant_id), lines: asked)
    expect(quote).to include(subtotal: 1_500, tax: 20, total: 1_520)
    make = lambda do |amount|
      Orders.create(db, actor: "spec", key: SecureRandom.uuid, merchant_id:, intent: "CAPTURE", amount: usd(amount),
                        lines: quote[:lines]).fetch("id")
    end
    expect(lines(make.call(1_520)).map { it.values_at(:kind, :amount, :tax) }).to eq([["SALE", 1_020, 20], ["SHIPPING", 500, 0]])
    expect { make.call(1_500) }.to raise_error(Orders::InvalidRequest, /add up to 1520/)
  end

  it "names what a payment link sold" do
    link = PaymentLinks.create(db, actor: "spec", key: SecureRandom.uuid, merchant_id:, title: "Workshop", pricing: "FIXED",
                                   currency: "USD", amount: 5_000)
    code = PaymentLinks.find!(db, merchant_id:, id: link)[:code]
    order = PaymentLinks.open_order(db, actor: "spec", key: SecureRandom.uuid, code:, amount: 5_000)
    expect(lines(order["id"])).to eq([{ kind: "SALE", name: "Workshop", quantity: 1, amount: 5_000, tax: 0, tax_ppm: nil }])
  end

  describe "at the till" do
    let(:till) { Jwallet::Core::TillService.new(db:) }
    let(:latte) { Till.save_item(db, merchant_id:, name: "Latte", price: 500) }

    def item(name, price, tax_rate_id) = Till.save_item(db, merchant_id:, name:, price:, tax_rate_id:)

    def ring_up(subtotal, *items)
      id = Till::Sales.create(db, actor: "spec", key: SecureRandom.uuid, merchant_id:, subtotal:,
                                  lines: items.map { { item_id: it[:id], quantity: 2 } })
      Till::Sales.find!(db, merchant_id:, id:)
    end

    it "adds tax to the prices, keeps it through a tip, and says so" do
      rate
      Till.set_tips(db, merchant_id:, tips: true)
      card = item("Gift wrap", 100, Tax::UNTAXED)
      sale = ring_up(1_280, latte, card)
      order = Till::Sales.open_order(db, code: sale[:code], tip: 200, total: 1_480)
      expect(Orders.lines(db, order[:id]).map { it.values_at(:kind, :amount, :tax, :product_id) })
        .to eq([["SALE", 1_080, 80, latte[:id]], ["SALE", 200, 0, card[:id]], ["TIP", 200, 0, nil]])
      seen = till.resolve_till_sale(v1::ResolveTillSaleRequest.new(code: sale[:code]), nil)
      expect(seen).to have_attributes(subtotal: v1::Money.new(amount_minor: 1_280, currency: "USD"), tax_added: true,
                                      taxes: [v1::TaxAmount.new(name: "Sales tax", percent_ppm: 80_000, amount_minor: 80)])
    end

    it "refuses a total without the tax, so nobody is charged more than they saw" do
      rate
      expect { ring_up(1_000, latte) }.to raise_error(Till::SaleClosed) { expect(it.code).to eq("till_price_changed") }
    end

    it "leaves prices alone when the tax is in them" do
      rate
      inclusive!
      sale = ring_up(1_000, latte)
      expect([Till::Sales.tax_added?(sale), Till::Sales.taxes(sale).first[:amount]]).to eq([false, 74])
      expect(till.resolve_till_sale(v1::ResolveTillSaleRequest.new(code: sale[:code]), nil).tax_number).to eq("M-1")
    end

    it "tells the till what it needs to show the total first" do
      food = rate(name: "Food", percent_ppm: 20_000)
      soup = till.save_till_item(v1::SaveTillItemRequest.new(merchant_id:, name: "Soup", price_minor: 700, tax_rate_id: food),
                                 nil)
      free = till.save_till_item(v1::SaveTillItemRequest.new(merchant_id:, name: "Stamp", price_minor: 100, tax_rate_id: "none"),
                                 nil)
      open = till.get_till(v1::GetTillRequest.new(merchant_id:), nil)
      expect(open.items.to_a).to eq([soup, free])
      expect(open.items.map(&:tax_rate_id)).to eq([food, "none"])
      expect(open.tax).to have_attributes(default_rate_id: food, inclusive: false)
      other = Tax.save_rate(db, merchant_id: new_merchant, name: "Theirs", percent_ppm: 1)[:id]
      expect { item("Soup", 700, other) }.to raise_error(Tax::NotFound)
    end
  end

  it "is set over gRPC" do
    service = Jwallet::Core::TaxService.new(db:)
    settings = service.save_tax_rate(v1::SaveTaxRateRequest.new(merchant_id:, name: "GST", percent_ppm: 90_000), nil)
    id = settings.default_rate_id
    settings = service.update_tax_settings(
      v1::UpdateTaxSettingsRequest.new(merchant_id:, default_rate_id: id, inclusive: true, number: "M90"), nil
    )
    expect(settings).to have_attributes(inclusive: true, number: "M90",
                                        rates: [v1::TaxRate.new(id:, name: "GST", percent_ppm: 90_000)])
    expect(service.archive_tax_rate(v1::ArchiveTaxRateRequest.new(merchant_id:, id:), nil).rates).to be_empty
    expect(service.get_tax_settings(v1::GetTaxSettingsRequest.new(merchant_id:), nil).default_rate_id).to eq("")
    expect { service.save_tax_rate(v1::SaveTaxRateRequest.new(merchant_id:, name: "", percent_ppm: 1), nil) }.to raise_error(GRPC::InvalidArgument)
    expect { service.archive_tax_rate(v1::ArchiveTaxRateRequest.new(merchant_id:, id:), nil) }.to raise_error(GRPC::NotFound)
  end
end
