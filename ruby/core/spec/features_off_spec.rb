# frozen_string_literal: true

require "jwallet/core/server"

# What each switch stops at a shop, and what goes on all the same: nobody loses
# what they already paid for because staff pressed a button.
RSpec.describe Features, :db do
  let(:shop) { new_merchant(fee_bps: 300) }
  let(:buyer) { signed_in_buyer }
  let(:wallet) { new_wallet(balance: 200_000, owner_id: buyer) }

  after { reset_features }

  def signed_in_buyer
    code = BuyerAccounts.start_sign_in(db, email: "off-#{SecureRandom.hex(4)}@example.com")
    BuyerAccounts.verify_sign_in(db, sign_in_id: code["sign_in_id"], code: code["code"]).dig("account", "buyer_id")
  end

  def off(key) = switch_feature(key, "SHOP_OFF", merchant_id: shop)
  def on(key) = switch_feature(key, "SHOP_CLEAR", merchant_id: shop)
  def switched_off(key) = raise_error(described_class::Off) { expect(it.key).to eq(key) }
  def refused(type, code) = raise_error(type) { expect(it.code).to eq(code) }
  def pay(order_id) = Payments.pay_with_wallet(db, actor: "spec", key: SecureRandom.uuid, order_id:, wallet_id: wallet)
  def refund(order_id) = Refunds.create_for_order(db, actor: "spec", key: SecureRandom.uuid, order_id:, amount: nil)

  describe "prepaid deals" do
    let(:offer) { create }

    def create(key: SecureRandom.uuid)
      Deals.create(db, actor: "spec", key:, merchant_id: shop, currency: "USD", price: 5_000, value: 5_500)
    end

    def buy(key: SecureRandom.uuid) = Deals.buy(db, actor: "spec", key:, offer_id: offer[:id], buyer_id: buyer)
    def usable = Prepaid.usable(db, merchant_id: shop, owner_id: buyer, currency: "USD")

    it "sells none, and what was sold can be spent and refunded" do
      bought = buy(key: "deal-#{shop}")
      started = buy
      pay(bought)
      off("deals")

      expect { create }.to switched_off("deals")
      expect { buy }.to refused(Deals::Refused, "deal_gone")
      expect(Deals.on_offer(db, merchant_id: shop, currency: "USD")).to be_empty
      expect(Deals.shops_of(db, buyer).flat_map { it[:deals] || it[:offers] || [] }).to be_empty
      # A repeated request, and one who was already paying.
      expect(buy(key: "deal-#{shop}")).to eq(bought)
      pay(started)
      expect(usable.sum { it[:balance] }).to eq(11_000)
      refund(bought)
      expect(usable.sum { it[:balance] }).to eq(5_500)

      on("deals")
      expect(buy).to be_a(String)
    end
  end

  describe "gift cards" do
    it "sells none, and cards already sold can be opened and spent" do
      page = GiftCards.set_shop(db, merchant_id: shop, enabled: true)
      buy = -> { GiftCards.buy(db, actor: "spec", key: SecureRandom.uuid, shop_code: page[:code], amount: 5_000) }
      card = GiftCards.sold!(db, buy.call.tap { pay(it) })
      off("gift_cards")

      expect { buy.call }.to raise_error(GiftCards::NotFound)
      expect { GiftCards.selling!(db, code: page[:code]) }.to raise_error(GiftCards::NotFound)
      expect { GiftCards.set_shop(db, merchant_id: shop, enabled: true) }.to switched_off("gift_cards")
      order_id = new_order(shop, 1_500)
      GiftCards.use(db, order_id:, code: card[:code])
      Payments.pay_with_prepaid(db, actor: "spec", key: SecureRandom.uuid, order_id:, buyer_id: nil)
      expect(GiftCards.find!(db, card[:code])[:balance]).to eq(3_500)
      expect(GiftCards.set_shop(db, merchant_id: shop, enabled: false)).to include(enabled: false)
    end
  end

  describe "discount codes" do
    it "takes none, and an order that has one keeps its price" do
      create = lambda do |code|
        Discounts.create(db, actor: "spec", key: SecureRandom.uuid, merchant_id: shop,
                             terms: { code:, kind: "PERCENT", currency: "USD", percent_bps: 2_000, min_spend: 0 })
      end
      create.call("SPRING")
      cheaper = new_order(shop, 1_000)
      Discounts.apply(db, order_id: cheaper, code: "SPRING")
      off("discounts")

      expect { create.call("SUMMER") }.to switched_off("discounts")
      expect { Discounts.apply(db, order_id: new_order(shop, 1_000), code: "SPRING") }
        .to refused(Discounts::Refused, "discount_unknown")
      before = balance_of(wallet)
      pay(cheaper)
      expect(before - balance_of(wallet)).to eq(800)
    end
  end

  describe "subscriptions" do
    let(:start) { Time.utc(2027, 1, 31, 9, 30) }

    def plan(name, amount = 25_00)
      Subscriptions::Plans.create(db, actor: "spec", key: SecureRandom.uuid, merchant_id: shop, name:, amount:,
                                      currency: "USD", period_unit: "MONTH")
    end

    def join(on, who: buyer)
      Subscriptions.join(db, now: start, actor: "spec", key: SecureRandom.uuid, plan_id: on[:id], buyer_id: who,
                             method: "WALLET", card_id: nil, due_today: 25_00)["subscription_id"]
    end

    it "lets nobody in, and members renew and can leave" do
      db[BuyerAccounts::ACCOUNTS].where(buyer_id: buyer).update(stripe_customer_id: "cus_#{buyer}")
      wallet
      monthly = plan("Coffee pass")
      id = join(monthly)
      off("subscriptions")

      expect { plan("Tea pass") }.to switched_off("subscriptions")
      expect(Subscriptions::Plans).not_to be_open(db, monthly)
      expect { join(monthly, who: signed_in_buyer) }.to refused(Subscriptions::Refused, "plan_closed")
      db[Subscriptions::TABLE].exclude(merchant_id: shop).exclude(due_at: nil).update(due_at: Time.utc(2100))
      Subscriptions.run(db, now: Time.utc(2027, 3, 1))
      expect(Subscriptions.charges(db, id).map { it[:status] }).to eq(%w[PAID PAID])
      Subscriptions.cancel(db, id:, by: "BUYER", at_once: true, now: Time.utc(2027, 3, 2))
      expect(Subscriptions.find!(db, id)[:status]).to eq("CANCELED")
    end
  end

  describe "online stores" do
    it "takes no new order, and hands over those that are placed" do
      bun = Catalog.save(db, merchant_id: shop, name: "Bun", price: 350, online: true)
      always = Store::Calendar::DAYS.to_h { [it, [[0, 1440]]] }
      slug = "off-#{SecureRandom.hex(4)}"
      Store.save(db, merchant_id: shop, slug:, hours: always, address: "1 Elm St", published: true)
      place = lambda do |key = SecureRandom.uuid|
        lines = [{ item_id: bun[:id], choices: [], quantity: 1 }]
        Store::Pickups.place(db, actor: "spec", key:, slug:, lines:, subtotal: 350, customer: "Ines", follow_url: "http://x/o/")
      end
      code = place.call("store-#{shop}")
      off("online_store")

      expect(Store.open!(db, slug:)[:paused_until]).to be > Time.now
      expect { place.call }.to refused(Store::Refused, "store_paused")
      expect(place.call("store-#{shop}")).to eq(code)
      order = Store::Pickups.follow(db, code:)
      pay(order[:order_id])
      expect(Store::Pickups.move(db, merchant_id: shop, id: order[:id], stage: "READY")).to include(stage: "READY")
      # The shop can still set it up.
      expect(Store.save(db, merchant_id: shop, address: "2 Elm St")).to include(address: "2 Elm St")
    end
  end

  describe "invoices" do
    it "sends none, and those already sent can be paid" do
      draft = lambda do
        fields = { customer_name: "Ada Lowe", customer_email: "ada@lowe.example", due_on: (Date.today + 14).iso8601,
                   lines: [{ name: "Garden plan", quantity: "1", price: 40_000 }] }
        Invoices.create(db, actor: "spec", key: SecureRandom.uuid, merchant_id: shop, kind: "INVOICE", fields:)
      end
      sent = Invoices.send_out(db, merchant_id: shop, id: draft.call)
      waiting = draft.call
      off("invoices")

      expect { draft.call }.to switched_off("invoices")
      expect { Invoices.send_out(db, merchant_id: shop, id: waiting) }.to switched_off("invoices")
      pay(Invoices::Customer.open_order(db, code: sent[:code], amount: 40_000)[:id])
      expect(Invoices.status(Invoices.find!(db, merchant_id: shop, id: sent[:id]))).to eq("PAID")
      on("invoices")
      expect(Invoices.send_out(db, merchant_id: shop, id: waiting)[:sent_at]).not_to be_nil
    end
  end

  describe "instant payouts" do
    it "offers only the free, standard kind" do
      off("instant_payouts")
      options = Payouts.options(db, merchant_id: shop, currency: "USD")
      expect(options["instant_blocked"]).to eq(options["blocked"] || "switched_off")
    end
  end

  describe "payments that share a transaction" do
    let(:orders) { Array.new(3) { new_order(shop, 1_000) } }

    it "saves each on its own" do
      allow(Payments::PaymentGroup).to receive(:new).and_call_original
      off("shared_payments")
      orders.each { pay(it) }
      expect(orders.map { Orders.find!(db, it)[:status] }).to all(eq("COMPLETED"))
      expect(balance_of(wallet)).to eq(200_000 - 3_000)
    end

    # The fast way breaks. The switch finds out, and payments go the slow way
    # with nobody doing anything.
    it "heals by itself when the shared way breaks" do
      orders
      wallet
      allow(Payments::PaymentGroup).to receive(:pay).and_raise(NoMethodError, "a bug in the shared way")
      attempt = lambda do |order_id|
        described_class::Watch.request(failure: Jwallet::Core::FeatureWatch::UNFORESEEN) { pay(order_id) } && :paid
      rescue NoMethodError
        :failed
      end
      expect(Array.new(6) { attempt.call(orders.first) }).to eq([*[:failed] * 5, :paid])
      expect(Orders.find!(db, orders.first)[:status]).to eq("COMPLETED")
      expect(db[Payments::TABLE].where(order_id: orders.first).count).to eq(1)
      expect(attempt.call(orders.last)).to eq(:paid)
    end
  end
end
