# frozen_string_literal: true

require_relative "support/bank_helpers"

RSpec.describe BankAccounts, :db do
  include BankHelpers

  let(:buyer_id) { new_buyer }

  it "links an account once and tells the buyer" do
    first = link_bank(buyer_id, fingerprint: buyer_id)
    expect(link_bank(buyer_id, fingerprint: buyer_id)).to eq(first)
    expect(described_class.list(db, buyer_id:)).to contain_exactly(include("bank_name" => "Maple Bank", "last4" => "6789"))
    expect(db[Sequel[:integration][:emails]].where(dedupe_key: "bank_account_added/#{first}").count).to eq(1)
  end

  it "allows three accounts per buyer" do
    3.times { link_bank(buyer_id) }
    expect { link_bank(buyer_id) }.to raise_error(described_class::Refused, /up to 3/)
  end

  it "allows an account in three wallets, not four" do
    3.times { link_bank(new_buyer, fingerprint: buyer_id) }
    expect { link_bank(buyer_id, fingerprint: buyer_id) }.to raise_error(described_class::Refused, /other wallets/)
  end

  it "refuses an account that was blocked under another name, even after it was removed" do
    other = new_buyer
    id = link_bank(other, fingerprint: buyer_id)
    described_class.remove(db, buyer_id: other, id:)
    Jwallet::Shared::Db.transaction(db) { described_class.block(db, id, "account_closed") }

    expect { link_bank(buyer_id, fingerprint: buyer_id) }.to raise_error(described_class::Refused)
  end

  it "refuses an account another wallet still owes money for" do
    other = new_buyer
    owing = Wallet.open(db, owner_id: other, currency: "USD")
    started = start_bank_topup(owing, link_bank(other, fingerprint: buyer_id), 1_000)
    report(started, "processing")
    pay_shop(owing, 1_000)
    bounce(started, "insufficient_funds")

    expect { link_bank(buyer_id, fingerprint: buyer_id) }.to raise_error(described_class::Refused)
  end

  it "keeps accounts private to their owner" do
    id = link_bank(new_buyer)
    expect { described_class.remove(db, buyer_id:, id:) }.to raise_error(described_class::NotFound)
  end
end
