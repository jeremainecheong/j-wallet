# frozen_string_literal: true

# Top-ups with a saved card: the PaymentIntent carries the Customer only when
# the card belongs to the wallet's owner.
RSpec.describe Topups, :db do
  def new_buyer
    started = BuyerAccounts.start_sign_in(db, email: "topup-cards-#{SecureRandom.hex(6)}@example.com")
    BuyerAccounts.verify_sign_in(db, sign_in_id: started["sign_in_id"], code: started["code"])["account"]["buyer_id"]
  end

  def save(buyer_id)
    SavedPaymentMethods.record(db, buyer_id:, stripe_payment_method_id: "pm_#{SecureRandom.hex(8)}", brand: "Visa",
                                   last4: "4242", exp_month: 12, exp_year: 2034)
  end

  let(:buyer_id) { new_buyer }
  let(:run) { SecureRandom.hex(4) }

  it "charges a saved card to its owner's Customer when they top up" do
    card = save(buyer_id)
    SavedPaymentMethods.record_customer(db, buyer_id:, stripe_customer_id: "cus_topup_#{run}")
    wallet_id = Wallet.open(db, owner_id: buyer_id, currency: "USD")
    result = described_class.start(db, actor: "spec", key: SecureRandom.uuid, wallet_id:, amount: usd(2_000),
                                       stripe_payment_method_id: card["stripe_payment_method_id"])
    expect(result["payment_attempt"]["stripe_customer_id"]).to eq("cus_topup_#{run}")

    other_wallet = Wallet.open(db, owner_id: new_buyer, currency: "USD")
    result = described_class.start(db, actor: "spec", key: SecureRandom.uuid, wallet_id: other_wallet, amount: usd(2_000),
                                       stripe_payment_method_id: card["stripe_payment_method_id"])
    expect(result["payment_attempt"]["stripe_customer_id"]).to be_nil
  end
end
