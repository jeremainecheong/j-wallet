# frozen_string_literal: true

RSpec.describe SavedPaymentMethods, :db do
  def new_buyer
    started = BuyerAccounts.start_sign_in(db, email: "cards-#{SecureRandom.hex(6)}@example.com")
    BuyerAccounts.verify_sign_in(db, sign_in_id: started["sign_in_id"], code: started["code"])["account"]["buyer_id"]
  end

  def save(buyer_id, last4: "4242", payment_method: "pm_#{SecureRandom.hex(8)}")
    described_class.record(db, buyer_id:, stripe_payment_method_id: payment_method, brand: "Visa", last4:, exp_month: 12,
                               exp_year: 2034)
  end

  let(:buyer_id) { new_buyer }
  let(:run) { SecureRandom.hex(4) }

  it "derives one Customer key per buyer and keeps the first Customer recorded" do
    setup = described_class.setup(db, buyer_id:)
    expect(setup).to include("stripe_customer_id" => "", "customer_idempotency_key" => "jwallet-buyer-customer-#{buyer_id}")

    expect(described_class.record_customer(db, buyer_id:, stripe_customer_id: "cus_first_#{run}")).to eq("cus_first_#{run}")
    expect(described_class.record_customer(db, buyer_id:, stripe_customer_id: "cus_second_#{run}")).to eq("cus_first_#{run}")
    expect(described_class.setup(db, buyer_id:)["stripe_customer_id"]).to eq("cus_first_#{run}")
    expect { described_class.record_customer(db, buyer_id:, stripe_customer_id: "acct_x") }
      .to raise_error(SavedPaymentMethods::InvalidRequest)
  end

  it "makes the first card the default and lists the default first" do
    first = save(buyer_id, last4: "4242")
    second = save(buyer_id, last4: "4444")
    expect(first["is_default"]).to be(true)
    expect(second["is_default"]).to be(false)
    expect(first["brand"]).to eq("visa")
    expect(described_class.list(db, buyer_id:).map { |c| c["id"] }).to eq([first["id"], second["id"]])

    described_class.set_default(db, buyer_id:, id: second["id"])
    expect(described_class.list(db, buyer_id:).map { |c| [c["id"], c["is_default"]] })
      .to eq([[second["id"], true], [first["id"], false]])
  end

  it "records the same PaymentMethod once" do
    card = save(buyer_id, payment_method: "pm_once_#{run}")
    expect(save(buyer_id, payment_method: "pm_once_#{run}")["id"]).to eq(card["id"])
    expect(described_class.list(db, buyer_id:).size).to eq(1)
  end

  it "hands the default to the newest card when the default is removed" do
    first = save(buyer_id)
    save(buyer_id)
    newest = save(buyer_id)
    described_class.remove(db, buyer_id:, id: first["id"])

    expect(described_class.list(db, buyer_id:).first).to include("id" => newest["id"], "is_default" => true)
    expect { described_class.remove(db, buyer_id:, id: first["id"]) }.to raise_error(SavedPaymentMethods::NotFound)
  end

  it "never lets one buyer see, use or change another buyer's card" do
    card = save(buyer_id, payment_method: "pm_private_#{SecureRandom.hex(4)}")
    described_class.record_customer(db, buyer_id:, stripe_customer_id: "cus_owner_#{run}")
    other = new_buyer

    expect { described_class.find!(db, buyer_id: other, id: card["id"]) }.to raise_error(SavedPaymentMethods::NotFound)
    expect { described_class.set_default(db, buyer_id: other, id: card["id"]) }.to raise_error(SavedPaymentMethods::NotFound)
    expect { described_class.remove(db, buyer_id: other, id: card["id"]) }.to raise_error(SavedPaymentMethods::NotFound)
    expect do
      described_class.record(db, buyer_id: other, stripe_payment_method_id: card["stripe_payment_method_id"], brand: "visa",
                                 last4: "4242", exp_month: 1, exp_year: 2030)
    end.to raise_error(SavedPaymentMethods::NotFound)

    pm = card["stripe_payment_method_id"]
    expect(described_class.customer_for(db, buyer_id:, stripe_payment_method_id: pm)).to eq("cus_owner_#{run}")
    expect(described_class.customer_for(db, buyer_id: other, stripe_payment_method_id: pm)).to be_nil
    expect(described_class.find!(db, buyer_id:, id: card["id"])["stripe_customer_id"]).to eq("cus_owner_#{run}")
  end

  it "validates card details and caps saved cards" do
    expect do
      described_class.record(db, buyer_id:, stripe_payment_method_id: "card_x", brand: "visa", last4: "4242", exp_month: 1,
                                 exp_year: 2030)
    end
      .to raise_error(SavedPaymentMethods::InvalidRequest)
    expect do
      described_class.record(db, buyer_id:, stripe_payment_method_id: "pm_x", brand: "visa", last4: "42", exp_month: 1,
                                 exp_year: 2030)
    end
      .to raise_error(SavedPaymentMethods::InvalidRequest)
    expect do
      described_class.record(db, buyer_id:, stripe_payment_method_id: "pm_x", brand: "visa", last4: "4242", exp_month: 13,
                                 exp_year: 2030)
    end
      .to raise_error(SavedPaymentMethods::InvalidRequest)

    SavedPaymentMethods::MAX_CARDS.times { save(buyer_id) }
    expect { save(buyer_id) }.to raise_error(SavedPaymentMethods::InvalidRequest, /up to 10/)
  end

  it "needs a buyer account" do
    expect { described_class.setup(db, buyer_id: SecureRandom.uuid) }.to raise_error(BuyerAccounts::NotFound)
    expect { save(SecureRandom.uuid) }.to raise_error(BuyerAccounts::NotFound)
  end

  it "charges a saved card to its owner's Customer when they top up" do
    card = save(buyer_id)
    described_class.record_customer(db, buyer_id:, stripe_customer_id: "cus_topup_#{run}")
    wallet_id = Wallet.open(db, owner_id: buyer_id, currency: "USD")
    result = Topups.start(db, actor: "spec", key: SecureRandom.uuid, wallet_id:, amount: usd(2_000),
                              stripe_payment_method_id: card["stripe_payment_method_id"])
    expect(result["payment_attempt"]["stripe_customer_id"]).to eq("cus_topup_#{run}")

    other_wallet = Wallet.open(db, owner_id: new_buyer, currency: "USD")
    result = Topups.start(db, actor: "spec", key: SecureRandom.uuid, wallet_id: other_wallet, amount: usd(2_000),
                              stripe_payment_method_id: card["stripe_payment_method_id"])
    expect(result["payment_attempt"]["stripe_customer_id"]).to be_nil
  end
end
