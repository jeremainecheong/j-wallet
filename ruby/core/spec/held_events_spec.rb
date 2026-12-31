# frozen_string_literal: true

require "open3"

RSpec.describe Jwallet::Shared::HeldEvents, :db do
  around do |example|
    ENV["EVENT_SHAPES"] = "hold"
    example.run
  ensure
    ENV["EVENT_SHAPES"] = "strict"
    outbox.where(partition_key: key).delete
  end

  let(:key) { SecureRandom.uuid }

  def write(**extra)
    Jwallet::Shared::Db.transaction(db) do
      Jwallet::Shared::Outbox.append(db, topic: "jwallet.payments.v1", partition_key: key, event_type: "store_order.ready",
                                         payload: { store_order_id: key, **extra })
    end
  end

  def outbox = db[Jwallet::Shared::Outbox::TABLE]
  def topic_of(event_id) = outbox.where(event_id:).get(:topic)

  it "keeps a payment going when its event does not fit, and holds the event" do
    wallet_id = new_wallet(balance: 1000)
    order_id = new_order(new_merchant, 400)
    allow(Jwallet::Shared::Events).to receive(:problems).and_call_original
    allow(Jwallet::Shared::Events).to receive(:problems).with(hash_including(event_type: "payment.succeeded"))
                                                        .and_return(["fee_minor is missing"])

    Payments.pay_with_wallet(db, actor: "spec", key: SecureRandom.uuid, order_id:, wallet_id:)

    expect(Orders.find!(db, order_id)[:status]).to eq("COMPLETED")
    expect(balance_of(wallet_id)).to eq(600)
    topics = outbox.where(partition_key: order_id).select_hash(:event_type, :topic)
    expect(topics).to include("payment.succeeded" => "held:jwallet.payments.v1", "order.completed" => "jwallet.payments.v1")
    outbox.where(partition_key: order_id).delete
  end

  it "sends on the ones that fit by now, as they were" do
    right = write
    wrong = write(colour: "red")
    fixed = write(colour: "blue")
    before = outbox.where(event_id: fixed).get(:created_at)
    expect([right, wrong, fixed].map { topic_of(it) }).to eq(["jwallet.payments.v1", *["held:jwallet.payments.v1"] * 2])

    outbox.where(event_id: fixed).update(payload: Sequel.cast(JSON.generate(store_order_id: key), :jsonb))
    sent, kept = described_class.release(db)

    expect(sent).to be >= 1
    expect(kept).to be >= 1
    expect([topic_of(wrong), topic_of(fixed)]).to eq(["held:jwallet.payments.v1", "jwallet.payments.v1"])
    expect(outbox.where(event_id: fixed).get(:created_at)).to eq(before)
    expect(described_class.list(db).find { it.event_id == wrong }.problems).to eq(["colour is not in the schema"])
  end

  it "has a command that shows them" do
    event_id = write(colour: "red")
    out, status = Open3.capture2e("bin/held-events")

    expect(status).to be_success
    expect(out).to match(/#{event_id}\tstore_order.ready\tcolour is not in the schema/)
  end
end
