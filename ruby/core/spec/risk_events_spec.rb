# frozen_string_literal: true

# What the changefeed on risk.assessments sends to Kafka fits the shape its
# readers are told about (ADR 0026). Nothing else would notice: these messages
# do not go through the outbox, which checks its own.
RSpec.describe Risk, :db do
  let(:query) { File.read(File.expand_path("../../../db/changefeeds/risk-checks.sql", __dir__))[/AS (SELECT .*);/m, 1] }

  def problems(row)
    Jwallet::Shared::Events.problems(topic: "jwallet.risk-checks.v1", event_type: "risk.assessed", value: JSON.parse(row))
  end

  it "sends checks to Kafka in the shape that was promised, for a payment and for a transfer" do
    sender = new_wallet(balance: 500_00)
    Wallet.transfer(db, actor: "spec", key: SecureRandom.uuid, from_wallet_id: sender, to_wallet_id: new_wallet,
                        amount: usd(100_00))
    order = new_order(new_merchant(fee_bps: 290), 45_00)
    Payments::CardPayments.start(db, actor: "spec", key: SecureRandom.uuid, order_id: order,
                                     payment_method_id: "pm_card_visa")
    described_class.flush
    newest = "ORDER BY created_at DESC LIMIT 2"
    rows = db.fetch("SELECT operation, row_to_json(sent)::STRING AS message FROM (#{query}) AS sent #{newest}").all

    expect(rows.map { it[:operation] }).to eq(%w[card_payment transfer])
    expect(rows.flat_map { problems(it[:message]) }).to be_empty
  end

  it "has every signal in that shape" do
    shape = Jwallet::Shared::Events.all.fetch(["jwallet.risk-checks.v1", "risk.assessed", 1]).schema

    expect(shape.dig("properties", "signals", "properties").keys).to eq(Risk::Signals::NAMES.keys)
  end
end
