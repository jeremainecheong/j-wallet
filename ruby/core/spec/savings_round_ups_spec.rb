# frozen_string_literal: true

# Round-ups read the purchases of packs/payments, so they are tested here.
RSpec.describe Savings::RoundUps, :db do
  let(:wallet) { new_wallet(balance: 10_000) }
  let(:shop) { new_merchant }
  let(:pot) { Savings.create(db, actor: "spec", key: SecureRandom.uuid, wallet_id: wallet, name: "Lisbon") }

  def saved = Savings.find!(db, wallet_id: wallet, pot_id: pot)[:balance]

  def pay(amount)
    Payments.pay_with_wallet(db, actor: "spec", key: SecureRandom.uuid, order_id: new_order(shop, amount), wallet_id: wallet)
  end

  def turn_on(multiple: 1, since: "1 hour")
    described_class.set(db, wallet_id: wallet, pot_id: pot, multiple:)
    db[described_class::TABLE].where(wallet_id: wallet).update(counted_to: Sequel.lit("now() - ?::INTERVAL", since))
  end

  def age_payments
    db[Sequel[:payments][:payments]].where(wallet_id: wallet)
                                    .update(created_at: Sequel.lit("created_at - INTERVAL '1 minute'"))
  end

  def waiting = described_class.find(db, Wallet.find!(db, wallet))
  def move_now = described_class.move_now(db, actor: "spec", key: SecureRandom.uuid, wallet_id: wallet)

  it "sets aside the change of each purchase in one deposit" do
    turn_on(multiple: 2)
    [450, 1_275, 300].each { pay(it) }
    age_payments
    expect(waiting).to include(multiple: 2, waiting: 150, purchases: 2)

    move_now
    expect([saved, balance_of(wallet)]).to eq([150, 10_000 - 2_025 - 150])
    expect(waiting).to include(waiting: 0, purchases: 0)
    expect(Wallet.activity(db, wallet_id: wallet).entries.first).to have_attributes(kind: :round_up, pot_name: "Lisbon")
    expect(Savings.moves(db, pot_id: pot).first.first).to include(kind: "ROUND_UP", purchases: 2)
    move_now
    expect(saved).to eq(150)
  end

  it "moves what there is when the balance is short, and lets the rest go" do
    turn_on(multiple: 5)
    pay(9_940)
    age_payments
    move_now
    expect([saved, balance_of(wallet)]).to eq([60, 0])
    expect(waiting).to include(waiting: 0)
  end

  it "runs once a day for each wallet, and skips the ones that are off" do
    turn_on(since: "21 hours")
    pay(450)
    age_payments
    described_class.run_due(db, limit: 10_000)
    expect(saved).to eq(50)
    pay(450)
    described_class.run_due(db, limit: 10_000)
    expect(saved).to eq(50)

    described_class.turn_off(db, wallet_id: wallet)
    db[described_class::TABLE].where(wallet_id: wallet).update(counted_to: Sequel.lit("now() - INTERVAL '2 days'"))
    described_class.run_due(db, limit: 10_000)
    expect(saved).to eq(50)
  end

  it "does not count purchases made while it was off" do
    turn_on
    described_class.turn_off(db, wallet_id: wallet)
    pay(450)
    age_payments
    described_class.set(db, wallet_id: wallet, pot_id: pot, multiple: 1)
    expect(waiting).to include(waiting: 0)
    expect { described_class.set(db, wallet_id: wallet, pot_id: pot, multiple: 3) }.to raise_error(Savings::InvalidRequest)
  end
end
