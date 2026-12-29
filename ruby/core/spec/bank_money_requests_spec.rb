# frozen_string_literal: true

require_relative "../packs/funding/spec/support/bank_helpers"

# Where bank top-ups and money requests meet.
RSpec.describe MoneyRequests, ".pay with bank money", :db do
  include BankHelpers

  let(:buyer_id) { new_buyer }
  let(:wallet) { Wallet.open(db, owner_id: buyer_id, currency: "USD") }

  it "waits until the bank has paid" do
    email = db[BuyerAccounts::ACCOUNTS].where(buyer_id:).get(:email)
    report(started = start_bank_topup(wallet, link_bank(buyer_id), 5_000), "processing")
    asked = described_class.create(db, actor: "spec", key: SecureRandom.uuid, requester_id: new_buyer, total: usd(1_500),
                                       own_share: 0, shares: [{ email:, amount_minor: 1_500 }],
                                       note: "Dinner", order_id: nil)
    request_id = described_class.ask!(db, asked)[:shares].first[:id]
    pay = -> { described_class.pay(db, actor: "spec", key: SecureRandom.uuid, request_id:, buyer_id:) }

    expect(&pay).to raise_error(Identity::LimitExceeded) { |e| expect(e.code).to eq("funds_not_cleared") }
    report(started, "succeeded")
    pay.call
    expect(balance_of(wallet)).to eq(3_500)
  end
end
