# frozen_string_literal: true

require "json"

# Across packs (orders, payments), so it lives outside them.
RSpec.describe Orders, ".complete!", :db do
  let(:merchant) { new_merchant }

  def events_for(order_id)
    db[Jwallet::Shared::Outbox::TABLE].where(partition_key: order_id).order(:created_at).all
  end

  it "publishes order.created and order.completed with merchant_id and the order object" do
    order_id = new_order(merchant, 1_000)
    Payments.pay_with_wallet(db, actor: "spec", key: SecureRandom.uuid, order_id:, wallet_id: new_wallet(balance: 1_000))

    created, completed = events_for(order_id).select { it[:event_type].start_with?("order.") }
    expect(created[:topic]).to eq("jwallet.payments.v1")
    payload = JSON.parse(created[:payload])
    expect(payload).to include("merchant_id" => merchant)
    expect(payload["order"]).to include("id" => order_id, "object" => "order", "amount" => 1_000, "currency" => "usd",
                                        "intent" => "capture", "status" => "created")
    expect(completed[:event_type]).to eq("order.completed")
    expect(JSON.parse(completed[:payload])).to include("payment_id" => a_kind_of(String))
    expect(JSON.parse(completed[:payload])["order"]).to include("status" => "completed")
  end
end
