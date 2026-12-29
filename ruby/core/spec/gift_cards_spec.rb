# frozen_string_literal: true

RSpec.describe GiftCards, :db do
  let(:merchant) { new_merchant(fee_bps: 300) }
  let(:shop) { described_class.set_shop(db, merchant_id: merchant, enabled: true) }
  let(:wallet) { new_wallet(balance: 100_000, owner_id: signed_in_buyer) }

  def signed_in_buyer
    code = BuyerAccounts.start_sign_in(db, email: "gift-#{SecureRandom.hex(4)}@example.com")
    BuyerAccounts.verify_sign_in(db, sign_in_id: code["sign_in_id"], code: code["code"]).dig("account", "buyer_id")
  end

  def refused(code) = raise_error(described_class::Refused) { expect(it.code).to eq(code) }

  def buy(amount = 5_000, key: SecureRandom.uuid, **words)
    described_class.buy(db, actor: "spec", key:, shop_code: shop[:code], amount:, **words)
  end

  def pay(order_id) = Payments.pay_with_wallet(db, actor: "spec", key: SecureRandom.uuid, order_id:, wallet_id: wallet)
  def bought(amount = 5_000, **) = described_class.sold!(db, buy(amount, **).tap { pay(it) })
  def left(card) = described_class.find!(db, card[:code])[:balance]

  def spend(order_id, buyer_id: nil)
    Payments.pay_with_prepaid(db, actor: "spec", key: SecureRandom.uuid, order_id:, buyer_id:)
  end

  describe "the shop" do
    it "sells them once switched on, from a page that keeps its address" do
      expect(described_class.shop(db, merchant)).to include(enabled: false, code: "")
      expect { described_class.selling!(db, merchant_id: merchant) }.to raise_error(described_class::NotFound)
      expect(described_class.selling!(db, code: shop[:code])).to include(merchant_id: merchant, currency: "USD")
      expect(described_class.set_shop(db, merchant_id: merchant, enabled: false)[:code]).to eq(shop[:code])
      expect { buy }.to raise_error(described_class::NotFound)
    end

    it "sees what it sold and still owes, without the codes" do
      card = bought(5_000)
      buy(2_000)
      order_id = new_order(merchant, 1_500)
      described_class.use(db, order_id:, code: card[:code])
      spend(order_id)
      found = described_class.results(db, merchant)
      expect(found).to include(sold: 1, taken: 5_000, unspent: 3_500)
      expect(found[:cards]).to contain_exactly(include(last4: card[:code][-4..], balance: 3_500, status: "ACTIVE"))
      expect(found[:cards].first.keys).not_to include(:code)
    end

    it "counts a card it refunded whole no more" do
      card = bought
      Refunds.create_for_order(db, actor: "spec", key: SecureRandom.uuid, order_id: card[:order_id], amount: nil)
      expect(described_class.results(db, merchant)).to include(sold: 0, taken: 0, unspent: 0)
      expect { described_class.use(db, order_id: new_order(merchant, 500), code: card[:code]) }.to refused("gift_empty")
    end
  end

  describe "buying one" do
    it "makes one order per key, and opens nothing until that is paid" do
      order_id = buy(key: "gift-#{merchant}", to_name: "Ana", message: "Happy\r\nbirthday", to_email: " Ana@Example.com ")
      expect(buy(key: "gift-#{merchant}", to_name: "Ana", message: "Happy\r\nbirthday",
                 to_email: " Ana@Example.com ")).to eq(order_id)
      expect(Orders.find!(db, order_id)).to include(amount: 5_000, prepaid_kind: "GIFT_CARD", merchant_reference: "$50 gift card")
      card = described_class.sold!(db, order_id)
      expect(card).to include(to_name: "Ana", message: "Happy\nbirthday", to_email: "ana@example.com", status: "WAITING")
      expect { described_class.find!(db, card[:code]) }.to raise_error(described_class::NotFound)
      pay(order_id)
      expect(described_class.find!(db,
                                   card[:code].upcase.scan(/.{4}/).join("-"))).to include(balance: 5_000,
                                                                                          merchant_name: a_kind_of(String))
    end

    it "takes no odd amounts, no links and no words that are too long" do
      [499, 50_001].each { |amount| expect { buy(amount) }.to raise_error(described_class::InvalidRequest) }
      [{ message: "see evil.example" }, { from_name: "www.evil" }, { message: "a" * 201 }, { to_name: "a" * 61 },
       { to_email: "nobody" }].each do |words|
        expect { buy(**words) }.to raise_error(described_class::InvalidRequest)
      end
    end
  end

  describe "using one" do
    it "is spent in parts by whoever has the code" do
      card = bought
      order_id = new_order(merchant, 1_200)
      expect(described_class.use(db, order_id:, code: card[:code])).to include(prepaid_amount: 1_200)
      expect(left(card)).to eq(5_000)
      spend(order_id)
      expect(left(card)).to eq(3_800)
    end

    it "goes with other cards on one order, and comes off again" do
      order_id = new_order(merchant, 9_000)
      [bought, bought(3_000)].each { described_class.use(db, order_id:, code: it[:code]) }
      expect(Orders.find!(db, order_id)[:prepaid_amount]).to eq(8_000)
      expect(described_class.remove(db, order_id:)[:prepaid_amount]).to eq(0)
    end

    it "is saved to the wallet of a buyer who is signed in, and then only theirs" do
      card = bought
      buyer, other = Array.new(2) { signed_in_buyer }
      order_id = new_order(merchant, 1_000)
      expect(described_class.use(db, order_id:, code: card[:code], buyer_id: buyer)).to include(prepaid_amount: 1_000)
      spend(order_id, buyer_id: buyer)
      expect(Prepaid.usable(db, merchant_id: merchant, owner_id: buyer, currency: "USD").map { it[:balance] }).to eq([4_000])
      [nil, other].each do |buyer_id|
        expect do
          described_class.use(db, order_id: new_order(merchant, 1_000), code: card[:code], buyer_id:)
        end.to refused("gift_claimed")
      end
      expect(described_class.claim(db, code: card[:code], buyer_id: buyer)[:owner_id]).to eq(buyer)
    end

    it "belongs to one person, however many save it at once" do
      card = bought
      buyers = Array.new(4) { signed_in_buyer }
      claim = lambda do |buyer_id|
        described_class.claim(db, code: card[:code], buyer_id:)[:owner_id]
      rescue described_class::Refused => e
        e.code
      end
      outcomes = buyers.map { |id| Thread.new { claim.call(id) } }.map(&:value)
      expect(outcomes.count("gift_claimed")).to eq(3)
      expect(buyers).to include(described_class.find!(db, card[:code])[:owner_id])
    end

    it "comes off a stranger's order once somebody saved it" do
      card = bought
      order_id = new_order(merchant, 1_000)
      described_class.use(db, order_id:, code: card[:code])
      described_class.claim(db, code: card[:code], buyer_id: signed_in_buyer)
      Jwallet::Shared::Db.transaction(db) { Prepaid.use!(db, order_id:, use: false) }
      expect(Orders.find!(db, order_id)[:prepaid_amount]).to eq(0)
    end

    it "works only at its shop, and not for another gift card" do
      card = bought
      other = new_order(new_merchant, 1_000)
      expect { described_class.use(db, order_id: other, code: card[:code]) }.to refused("gift_other_shop")
      expect { described_class.use(db, order_id: buy(1_000), code: card[:code]) }.to refused("gift_not_here")
      expect { described_class.use(db, order_id: other, code: "nothing") }.to raise_error(described_class::NotFound)
    end

    it "is not paid for with a deal" do
      Deals.create(db, actor: "spec", key: SecureRandom.uuid, merchant_id: merchant, price: 5_000, value: 5_500, currency: "USD")
      offers = ->(order_id) { Deals.on_offer(db, merchant_id: merchant, currency: "USD", paying_for: order_id) }
      expect(offers.call(buy)).to be_empty
      expect(offers.call(new_order(merchant, 2_000)).size).to eq(1)
    end

    it "waits while its payment is looked into, and ends if that is lost" do
      card = bought
      credits = db[Prepaid::CREDITS].where(id: card[:credit_id])
      { "FROZEN" => "gift_checking", "CANCELLED" => "gift_gone" }.each do |status, code|
        credits.update(status:)
        expect { described_class.use(db, order_id: new_order(merchant, 500), code: card[:code]) }.to refused(code)
      end
    end
  end
end
