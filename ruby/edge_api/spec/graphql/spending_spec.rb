# frozen_string_literal: true

require "rails_helper"
require_relative "support"

RSpec.describe Spending do
  include BuyerGraphqlHelpers

  let(:v1) { Jwallet::Core::V1 }
  let(:wallet_id) { BuyerGraphqlHelpers::WALLET_ID }

  before { stub_wallet(balance: 7_500) }

  it "reads spending by month and shop, with budgets" do
    shop = v1::ShopSpending.new(merchant_id: "m-1", merchant_name: "Kinfolk Coffee", amount_minor: 4_920, purchases: 8)
    month = v1::SpendingMonth.new(month: "2027-01", amount_minor: 4_920, purchases: 8, shops: [shop])
    budget = v1::Budget.new(amount_minor: 60_000, spent_minor: 4_920)
    allow(spending_stub).to receive(:get_spending)
      .with(v1::GetSpendingRequest.new(wallet_id:, time_zone: "Asia/Singapore", months: 6), anything)
      .and_return(v1::GetSpendingResponse.new(months: [month], budgets: [budget]))
    query = '{ viewer { wallet { spending(timeZone: "Asia/Singapore") { months { month amount { amountMinor } ' \
            "shops { merchantName purchases } } budgets { merchantId spent { amountMinor } } } } } }"
    expect(run_graphql(query).dig("data", "viewer", "wallet", "spending")).to eq(
      "months" => [{ "month" => "2027-01", "amount" => { "amountMinor" => "4920" },
                     "shops" => [{ "merchantName" => "Kinfolk Coffee", "purchases" => 8 }] }],
      "budgets" => [{ "merchantId" => nil, "spent" => { "amountMinor" => "4920" } }]
    )
  end

  it "sets a budget, and passes on why not" do
    mutation = 'mutation { setBudget(input: { merchantId: "m-1", amountMinor: "6000", timeZone: "UTC" }) ' \
               "{ errors { code message } } }"
    wanted = v1::SetBudgetRequest.new(wallet_id:, merchant_id: "m-1", amount_minor: 6_000, time_zone: "UTC")
    allow(spending_stub).to receive(:set_budget).with(wanted, anything).and_return(v1::SetBudgetResponse.new)
    expect(run_graphql(mutation).dig("data", "setBudget", "errors")).to eq([])

    refused = GRPC::NotFound.new("shop not found", { "error-code" => "resource_missing" })
    allow(spending_stub).to receive(:set_budget).and_raise(refused)
    expect(run_graphql(mutation).dig("data", "setBudget",
                                     "errors")).to eq([{ "code" => "NOT_FOUND", "message" => "shop not found" }])
  end
end
