# frozen_string_literal: true

# A live merchant takes payments only once the platform clears it (verified
# Stripe account, no restriction). A test one starts at once. Lives outside the packs
# because it exercises orders and payments together with onboarding.
RSpec.describe Merchants, ".lock_payable!", :db do
  let(:account_id) { "acct_#{SecureRandom.hex(8)}" }

  def create_order(merchant_id)
    Orders.create(db, actor: "spec", key: SecureRandom.uuid, merchant_id:, intent: "CAPTURE", amount: usd(500))
  end

  def verified_snapshot
    { "id" => account_id, "charges_enabled" => true, "payouts_enabled" => true, "details_submitted" => true,
      "capabilities" => { "transfers" => "active" },
      "requirements" => { "currently_due" => [], "past_due" => [], "pending_verification" => [], "disabled_reason" => nil } }
  end

  it "takes a new test merchant's first order before it is verified" do
    expect(create_order(new_merchant(verified: false))).to include("status" => "CREATED")
  end

  it "refuses live orders until the merchant is verified" do
    merchant_id = new_merchant(verified: false)
    db[Sequel[:onboarding][:merchants]].where(id: merchant_id).update(mode: "LIVE")
    expect { create_order(merchant_id) }.to raise_error(Onboarding::NotEligible, /no_connected_account/)

    Onboarding.submit_application(
      db, actor: "spec", key: SecureRandom.uuid,
          application: { merchant_id:, business_type: "individual", legal_name: "Rae Lin", country: "US",
                         support_email: "rae@shop.example",
                         representative: { first_name: "Rae", last_name: "Lin", email: "rae@shop.example" } }
    )
    Onboarding.record_connected_account(db, merchant_id:, stripe_account_id: account_id)
    expect { create_order(merchant_id) }.to raise_error(Onboarding::NotEligible, /capability_transfers_inactive/)

    Onboarding.apply_account(db, snapshot: verified_snapshot, observed_at: Time.now.utc.iso8601(6))
    expect(create_order(merchant_id)).to include("status" => "CREATED")
  end

  it "refuses payment of an existing order once payments are restricted" do
    merchant_id = new_merchant
    order_id = create_order(merchant_id).fetch("id")
    Onboarding.restrict(db, actor: "ops:amy", key: SecureRandom.uuid, merchant_id:,
                            product: "accept_payments", reason: "kyb_review")
    wallet_id = new_wallet(balance: 1_000)

    expect { Payments.pay_with_wallet(db, actor: "spec", key: SecureRandom.uuid, order_id:, wallet_id:) }
      .to raise_error(Onboarding::NotEligible, /restricted:kyb_review/)
  end
end
