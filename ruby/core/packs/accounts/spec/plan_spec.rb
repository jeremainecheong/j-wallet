# frozen_string_literal: true

require_relative "support"

# How organisations are billed: packs/billing owns the rules, and this pack
# asks it before adding anything a plan limits.
RSpec.describe Accounts, :db do
  let(:owner) { new_user }
  let(:organisation) { new_organisation(owner:) }

  def invite(email) = Accounts::Invites.create(db, **actor(organisation, owner), email:, role: "VIEWER")

  it "is one billing customer for its test and live merchants, on the free plan's rates" do
    merchants = organisation.values_at("test_merchant_id", "live_merchant_id")
    expect(merchants.map { Billing.account_id_for(db, it) }).to all(eq(organisation["id"]))
    expect(Billing.overview(db, merchants.first)["rates"]).to include("card_fee_bps" => 330, "wallet_fee_bps" => 150)
  end

  it "limits the team by plan, counting open invites, and lets an invite be sent again" do
    2.times { invite("one@example.com") }
    expect { invite("two@example.com") }.to raise_error(Billing::LimitReached, /Starter plan includes up to 2 team members/)
  end
end
