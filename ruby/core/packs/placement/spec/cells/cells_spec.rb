# frozen_string_literal: true

require_relative "cells"
require "jwallet/core/wallet_service"
require "jwallet/core/right_cell"

RSpec.describe Placement, :cells, :db do
  it "pays a shop in another cell, and refunds go home" do
    before = owed
    shop = shop_in("a")
    wallet = wallet_in("b", 5_000)
    # The order is made by whichever core the shop's request reached.
    id = order("c", shop, 2_000)
    expect(Jwallet::Shared::Ids.mark_of(id)).to eq(Jwallet::Shared::Ids.mark("a"))
    paid = pay("b", id, wallet, key: "k-#{wallet}")
    expect(pay("b", id, wallet, key: "k-#{wallet}")).to eq(paid)
    expect(balance_in("b", wallet)).to eq(3_000)

    %w[a c].each { |cell| refund(cell, id, shop, 500) }
    expect(balance_in("b", wallet)).to eq(4_000)
    expect(in_cell("a") { Funds.merchant_pending_balance(db, shop, "USD") }).to eq(2_000 - 58 - 1_000)
    expect(owed).to eq(before)
  end

  it "tells the buyer what the money went to" do
    shop = shop_in("a")
    wallet = wallet_in("b", 5_000)
    id = order("a", shop, 700)
    pay("b", id, wallet)
    refund("a", id, shop, 200)
    entries = in_cell("b") { Wallet.activity(db, wallet_id: wallet).entries.first(2) }
    expect(entries.map { [it.kind, it.amount.amount_minor, it.merchant_name, it.order_id] })
      .to eq([[:refund, 200, "Spec Shop", id], [:order_payment, -700, "Spec Shop", id]])
  end

  it "refuses what would be refused in one cell, and gives the money back" do
    shop = shop_in("a")
    poor = wallet_in("b", 100)
    rich = wallet_in("b", 5_000)
    id = order("a", shop, 1_000)
    expect { pay("b", id, poor) }.to raise_error(Ledger::InsufficientFunds)
    pay("b", id, rich)
    2.times { expect { pay("b", id, rich, key: "again-#{rich}") }.to raise_error(Orders::NotPayable) }
    expect([balance_in("b", poor), balance_in("b", rich)]).to eq([100, 4_000])
  end

  it "never takes a visiting wallet for the real one" do
    shop = shop_in("a")
    wallet = wallet_in("b", 5_000)
    pay("b", order("a", shop, 1_000), wallet)
    expect { described_class.check_wallet!(db, wallet) }.to raise_error(Placement::WrongCell) { expect(it.cell).to eq("b") }

    request = Jwallet::Core::V1::GetBalanceRequest.new(wallet_id: wallet)
    asked = proc { Jwallet::Core::RightCell.new.request_response(request:, method: nil) { :answered } }
    allow(Jwallet::Core).to receive(:db) { db }
    expect(&asked).to raise_error(GRPC::FailedPrecondition) { expect(it.metadata).to include("error-code" => "wrong_cell", "cell" => "b") }
    expect(in_cell("b", &asked)).to eq(:answered)
  end

  it "knows a visitor whose id is from before there were cells" do
    allow(Jwallet::Shared::Ids).to receive(:lasting) { SecureRandom.uuid }
    shop = shop_in("a")
    wallet = wallet_in("b", 5_000)
    pay("b", order("a", shop, 1_000), wallet)
    expect { described_class.check_wallet!(db, wallet) }.to raise_error(Placement::WrongCell)
    in_cell("b") { expect(described_class.check_wallet!(db, wallet)).to be_nil }
  end

  describe "a shop that moves" do
    let(:shop) { shop_in("a") }
    let(:caretaker) { described_class.caretaker(db, shop, cluster: "c") }

    after { caretaker.stop }

    def bring_to(name)
      gate = Placement::Gate.new(db, shop)
      deadline = Time.now + 20
      caretaker.tick(name) until gate.live&.name == name || Time.now > deadline
      expect(gate.live&.name).to eq(name)
    end

    def differences
      home, away = CellHelpers.dbs.values_at("a", "c")
      Placement::Catalog::PARTS.reduce({}) { |all, part| all.merge(Placement::Audit.differences(home, away, shop, part:)) }
    end

    it "takes payments from every cell, there and back, and the books agree" do
      before = owed
      wallets = %w[a b c].to_h { [it, wallet_in(it, 10_000)] }
      old = order("a", shop, 1_000)
      pay("b", old, wallets["b"])
      %w[c a].each do |place|
        bring_to(place)
        wallets.each do |cell, wallet|
          id = order(wallets.keys.sample, shop, 1_000)
          pay(cell, id, wallet)
          refund("b", id, shop, 400)
        end
      end
      refund("c", old, shop, 1_000)
      expect(wallets.map { |cell, wallet| balance_in(cell, wallet) }).to eq([8_800, 8_800, 8_800])

      deadline = Time.now + 10
      sleep 0.2 while owed != before && Time.now < deadline
      expect(owed).to eq(before)
      sleep 0.2 while differences.any? && Time.now < deadline
      expect(differences).to eq({})
    end
  end
end
