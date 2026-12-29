# frozen_string_literal: true

require "rails_helper"
require_relative "support"

RSpec.describe Types::WalletType do
  include BuyerGraphqlHelpers

  let(:v1) { Jwallet::Core::V1 }
  let(:query) do
    <<~GRAPHQL
      query($first: Int, $after: String) {
        viewer { wallet { activity(first: $first, after: $after) {
          entries { id kind amount { amountMinor currency } createdAt orderId orderReference merchantName counterpartyId cardBrand cardLast4 }
          nextCursor
        } } }
      }
    GRAPHQL
  end

  def entry(**fields)
    v1::ActivityEntry.new(id: "p-1", kind: :ACTIVITY_KIND_ORDER_PAYMENT, amount: usd(-1_850),
                          created_at: Google::Protobuf::Timestamp.new(seconds: 1_796_000_000), **fields)
  end

  before { stub_wallet(balance: 0) }

  it "returns the ledger statement with what explains each entry" do
    response = v1::ListActivityResponse.new(
      entries: [entry(order_id: "order-1", order_reference: "INV-1042", merchant_name: "Corner Shop"),
                entry(id: "p-2", kind: :ACTIVITY_KIND_TRANSFER_RECEIVED, amount: usd(500), counterparty_owner_id: "buyer-2"),
                entry(id: "a-3", kind: :ACTIVITY_KIND_CARD_PAYMENT, card_brand: "visa", card_last4: "4242")],
      next_cursor: "c2"
    )
    allow(wallet_stub).to receive(:list_activity)
      .with(having_attributes(wallet_id: BuyerGraphqlHelpers::WALLET_ID, limit: 2, cursor: "c1"), anything).and_return(response)

    page = run_graphql(query, variables: { "first" => 2, "after" => "c1" }).dig("data", "viewer", "wallet", "activity")
    expect(page["nextCursor"]).to eq("c2")
    expect(page["entries"].first).to include("kind" => "ORDER_PAYMENT", "orderId" => "order-1", "orderReference" => "INV-1042",
                                             "merchantName" => "Corner Shop", "counterpartyId" => nil,
                                             "amount" => { "amountMinor" => "-1850", "currency" => "USD" })
    expect(page["entries"].first["createdAt"]).to start_with("2026-")
    expect(page["entries"][1]).to include("kind" => "TRANSFER_RECEIVED", "counterpartyId" => "buyer-2", "orderId" => nil)
    expect(page["entries"].last).to include("kind" => "CARD_PAYMENT", "cardBrand" => "visa", "cardLast4" => "4242")
  end

  it "passes on what to look for" do
    allow(wallet_stub).to receive(:list_activity)
      .with(having_attributes(search: "flat white", kinds: %i[ACTIVITY_KIND_REFUND], before: nil,
                              from: having_attributes(seconds: 1_796_083_200)), anything)
      .and_return(v1::ListActivityResponse.new(entries: [entry]))
    found = run_graphql(<<~GRAPHQL).dig("data", "viewer", "wallet", "activity", "entries")
      { viewer { wallet { activity(search: "flat white", kinds: [REFUND], from: "2026-12-01T00:00:00Z") { entries { id } } } } }
    GRAPHQL
    expect(found).to eq([{ "id" => "p-1" }])
  end

  it "gives the wallet's months" do
    month = v1::StatementMonth.new(month: "2026-12", starts_at: { seconds: 1_796_054_400 }, ends_at: { seconds: 1_798_732_800 },
                                   opening: usd(100), closing: usd(250), money_in: usd(200), money_out: usd(50), saved: usd(0))
    allow(wallet_stub).to receive(:list_statements)
      .with(having_attributes(time_zone: "Asia/Singapore",
                              months: 12), anything).and_return(v1::ListStatementsResponse.new(months: [month]))
    months = run_graphql(<<~GRAPHQL).dig("data", "viewer", "wallet", "statements")
      { viewer { wallet { statements(timeZone: "Asia/Singapore") { month startsAt endsAt closing { amountMinor } } } } }
    GRAPHQL
    expect(months).to eq([{ "month" => "2026-12", "startsAt" => "2026-11-30T16:00:00Z", "endsAt" => "2026-12-31T16:00:00Z",
                            "closing" => { "amountMinor" => "250" } }])
  end

  it "ends with a null cursor and refuses a bad page size or cursor" do
    allow(wallet_stub).to receive(:list_activity).and_return(v1::ListActivityResponse.new(entries: []))
    expect(run_graphql(query).dig("data", "viewer", "wallet", "activity")).to eq("entries" => [], "nextCursor" => nil)

    expect(run_graphql(query, variables: { "first" => 500 })["errors"].first["message"]).to include("between 1 and 100")
    allow(wallet_stub).to receive(:list_activity).and_raise(GRPC::InvalidArgument.new("cursor is not valid"))
    expect(run_graphql(query, variables: { "after" => "junk" })["errors"].first["message"]).to include("not a cursor")
  end
end
