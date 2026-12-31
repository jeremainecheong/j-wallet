# frozen_string_literal: true

require "jwallet/shadow"

RSpec.describe Jwallet::Shadow::Books do
  # A database that says how many orders there are, in which states, and what one shop has.
  def database(orders: 3, states: { "PAID" => 3 }, fees: 41, total: 900, newer: 500, uneven: 0)
    account = { owner_type: "merchant", purpose: "available", currency: "USD" }
    answers = {
      /information_schema/ => { "status" => "text", "fee_minor" => "bigint", "payload" => "jsonb" }.map do |column_name, type|
        { name: "orders.orders", column_name:, data_type: type }
      end,
      /jsonb_each/ => [{ key: "fee_minor", n: orders, total: fees.to_s }],
      /AS state/ => states.map { |state, n| { state:, n: } },
      /AS rows/ => [{ rows: orders, fee_minor: fees.to_s }],
      /HAVING/ => [{ n: uneven }],
      /ledger_accounts/ => [{ id: "one", **account, amount: total }, { id: SecureRandom.uuid, **account, amount: newer }]
    }
    Sequel.mock(fetch: ->(sql) { answers.find { |asked, _| asked.match?(sql) }.last })
  end

  def differences(**new) = described_class.new(old: database, new: database(**new)).call.map(&:to_h)

  it "finds nothing between two that agree, though a new account has another id on each" do
    expect(differences).to be_empty
  end

  it "says which table differs, and in what" do
    expect(differences(orders: 2, states: { "PAID" => 2 }).map { it[:field] })
      .to eq(["orders.orders rows", "orders.orders payload keys", "orders.orders by status"])
    expect(differences(fees: 40).map { it[:field] }).to eq(["orders.orders sum of fee_minor", "orders.orders payload amounts"])
  end

  it "says whose balance differs, and that some new account's does" do
    expect(differences(total: 899)).to eq([{ field: "balance of merchant available one", old: 900, new: 899 }])
    expect(differences(newer: 499).map { it[:field] }).to eq(["balances of new accounts"])
  end

  it "wants every journal and every balance to add up" do
    expect(described_class.balanced?(database)).to be(true)
    expect(described_class.balanced?(database(uneven: 1))).to be(false)
  end
end
