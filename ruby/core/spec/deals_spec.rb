# frozen_string_literal: true

RSpec.describe Deals, :db do
  let(:merchant) { new_merchant }

  def offer(price = 5_000, value = 5_500, key: SecureRandom.uuid, shop: merchant)
    described_class.create(db, actor: "spec", key:, merchant_id: shop, currency: "USD", price:, value:)
  end

  def on_offer(shop = merchant) = described_class.on_offer(db, merchant_id: shop, currency: "USD").map { it[:price] }
  def refused(code) = raise_error(described_class::Refused) { expect(it.code).to eq(code) }

  it "is offered once per key, cheapest first, until the shop stops it" do
    offer(10_000, 11_500)
    made = offer(5_000, 5_500, key: "once-#{merchant}")
    expect(offer(5_000, 5_500, key: "once-#{merchant}")[:id]).to eq(made[:id])
    expect(on_offer).to eq([5_000, 10_000])
    2.times { described_class.stop(db, merchant_id: merchant, id: made[:id]) }
    expect(on_offer).to eq([10_000])
    expect(described_class.list(db, merchant_id: merchant).map { it[:status] }).to eq(%w[ACTIVE STOPPED])
  end

  it "belongs to one shop" do
    made = offer
    expect(on_offer(new_merchant)).to be_empty
    expect { described_class.stop(db, merchant_id: new_merchant, id: made[:id]) }.to raise_error(described_class::NotFound)
  end

  it "must be worth buying, and not a slip of the finger" do
    [[5_000, 5_000], [5_000, 7_501], [499, 600], [50_001, 55_000]].each do |price, value|
      expect { offer(price, value) }.to raise_error(described_class::InvalidRequest)
    end
    expect(offer(5_000, 7_500)).to include(price: 5_000, value: 7_500)
  end

  it "can be put in things, which have to add up" do
    pack = { currency: "USD", item: " Flat white ", pieces: 10, paid_pieces: 9 }
    create = lambda do |**terms|
      described_class.create(db, actor: "spec", key: SecureRandom.uuid, merchant_id: merchant, **pack, **terms)
    end
    made = create.call(price: 4_500, value: 5_000)
    expect(made).to include(item: "Flat white", pieces: 10, paid_pieces: 9)
    expect(described_class.name(made)).to eq("Flat white, 10 for the price of 9")
    [{ value: 5_100 }, { item: " " }, { paid_pieces: 10 }, { pieces: 51 }, { value: 5_005, price: 4_505 }].each do |wrong|
      expect { create.call(price: 4_500, value: 5_000, **wrong) }.to raise_error(described_class::InvalidRequest)
    end
  end

  it "leaves a customer with few to choose from, also when two people add one at once" do
    3.times { offer(1_000 + it, 1_200) }
    add = lambda do |i|
      offer(2_000 + i, 2_500) && :made
    rescue described_class::Refused => e
      e.code
    end
    outcomes = Array.new(4) { |i| Thread.new { add.call(i) } }.map(&:value)
    expect(outcomes.count(:made)).to eq(1)
    expect(outcomes - [:made]).to all(eq("deal_too_many"))
    expect(on_offer.size).to eq(4)
  end

  describe "buying one" do
    let(:merchant) { new_merchant(fee_bps: 300) }
    let(:buyer) { signed_in_buyer }
    let(:wallet) { new_wallet(balance: 200_000, owner_id: buyer) }

    def signed_in_buyer
      code = BuyerAccounts.start_sign_in(db, email: "deal-#{SecureRandom.hex(4)}@example.com")
      BuyerAccounts.verify_sign_in(db, sign_in_id: code["sign_in_id"], code: code["code"]).dig("account", "buyer_id")
    end

    def buy(made, key: SecureRandom.uuid, by: buyer)
      described_class.buy(db, actor: "spec", key:, offer_id: made[:id], buyer_id: by)
    end

    def pay(order_id) = Payments.pay_with_wallet(db, actor: "spec", key: SecureRandom.uuid, order_id:, wallet_id: wallet)
    def bought(made = offer) = buy(made).tap { pay(it) }
    def usable = Prepaid.usable(db, merchant_id: merchant, owner_id: buyer, currency: "USD")
    def doing(made) = described_class.results(db, [made[:id]])[made[:id]]
    def refund(order_id) = Refunds.create_for_order(db, actor: "spec", key: SecureRandom.uuid, order_id:, amount: nil)

    def spend(amount)
      order_id = new_order(merchant, amount)
      Jwallet::Shared::Db.transaction(db) do
        Prepaid.put_own!(db, order_id:, credit_ids: usable.map { it[:id] }, buyer_id: buyer)
      end
      Payments.pay_with_prepaid(db, actor: "spec", key: SecureRandom.uuid, order_id:, buyer_id: buyer)
    end

    it "makes one order per key, and gives nothing until that is paid" do
      made = offer
      order_id = buy(made, key: "buy-#{merchant}")
      expect(buy(made, key: "buy-#{merchant}")).to eq(order_id)
      expect(Orders.find!(db, order_id)).to include(amount: 5_000, prepaid_kind: "DEAL",
                                                    merchant_reference: "$55 to spend for $50")
      expect([usable, doing(made)]).to eq([[], { sold: 0, taken: 0, unspent: 0 }])
      pay(order_id)
      expect(usable.map { it[:balance] }).to eq([5_500])
      expect(doing(made)).to eq(sold: 1, taken: 5_000, unspent: 5_500)
    end

    it "pays the shop as it is spent, and gives back the unspent share of what was paid" do
      made = offer
      order_id = bought(made)
      before = Funds.merchant_pending_balance(db, merchant, "USD")
      spend(1_100)
      expect(Funds.merchant_pending_balance(db, merchant, "USD")).to eq(before + 1_100)
      expect(doing(made)).to eq(sold: 1, taken: 5_000, unspent: 4_400)
      refund(order_id)
      expect(balance_of(wallet)).to eq(200_000 - 1_000)
      expect(doing(made)).to eq(sold: 1, taken: 1_000, unspent: 0)
    end

    it "can be taken back when balance and card paid for it together" do
      order_id = buy(offer)
      FundingPlans.approve(db, actor: "spec", key: SecureRandom.uuid, order_id:, buyer_id: buyer, wallet_id: wallet,
                               wallet_amount: 1, stripe_payment_method_id: "pm_x", card_amount: 4_999)
      attempt = FundingPlans.execute(db, actor: "spec", key: SecureRandom.uuid, order_id:)["payment_attempt"]
      Payments::CardPayments.apply_payment_intent(
        db, attempt_id: attempt["attempt_id"], source: "api",
            payment_intent: { "id" => "pi_#{order_id}", "status" => "succeeded", "amount" => 4_999, "currency" => "usd",
                              "amount_received" => 4_999, "latest_charge" => "ch_x",
                              "metadata" => { "jwallet_attempt_id" => attempt["attempt_id"] } }
      )
      expect(refund(order_id).sum { it["amount_minor"] }).to eq(5_000)
      expect(usable).to be_empty
    end

    it "does not count one that was taken back whole" do
      made = offer
      refund(bought(made))
      expect(doing(made)).to eq(sold: 0, taken: 0, unspent: 0)
      expect(balance_of(wallet)).to eq(200_000)
    end

    it "is refused once stopped, for good for that key, and what was bought still works" do
      made = offer
      bought(made)
      described_class.stop(db, merchant_id: merchant, id: made[:id])
      2.times { expect { buy(made, key: "late-#{merchant}") }.to refused("deal_gone") }
      expect { spend(1_000) }.to change { usable.first[:balance] }.by(-1_000)
    end

    it "stops at what one buyer may have waiting at one shop" do
      made = offer(50_000, 60_000)
      bought(made)
      expect { buy(made) }.to refused("deal_too_much_held")
      expect(buy(made, by: signed_in_buyer)).to be_a(String)
    end

    it "is for people with an account" do
      expect { buy(offer, by: SecureRandom.uuid) }.to raise_error(BuyerAccounts::NotFound)
    end

    it "shows a buyer what they have where, and what the shops they know sell" do
      expect(described_class.shops_of(db, buyer)).to be_empty
      known = new_merchant
      other = offer(2_000, 2_300, shop: known)
      pay(new_order(known, 500))
      made = offer
      bought(made)
      offer(shop: new_merchant)
      expect(described_class.shops_of(db, buyer)).to match(
        [include(merchant_id: merchant, held: 5_500, frozen: 0, name: "Spec Shop", offers: [include(id: made[:id])]),
         include(merchant_id: known, held: 0, offers: [include(id: other[:id])])]
      )
    end
  end
end
