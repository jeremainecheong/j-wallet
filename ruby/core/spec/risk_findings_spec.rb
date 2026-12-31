# frozen_string_literal: true

require "karafka"
require "jwallet/core/findings_consumer"

# From what Flink writes to Kafka to what a check does about it.
RSpec.describe Risk::Findings, :db do
  let(:now) { Time.now }
  let(:id) { SecureRandom.uuid }

  before { described_class.forget! }
  after { described_class.forget! }

  def ms(time) = (time.to_f * 1000).round

  def message(pattern: "passed_along", kind: "buyer", value: id, seen_at: now, lasts: 3600, evidence: { "amount" => 200 })
    { id: SecureRandom.uuid, event_type: "risk.found", schema_version: 1, pattern:, kind:, value:, first_at: ms(seen_at - 60),
      seen_at: ms(seen_at), expires_at: ms(seen_at + lasts), evidence: }.to_json
  end

  def keep(*messages) = described_class.keep(db, messages.map { Risk::Findings::Found.parse(it) }).tap { described_class.forget! }
  def kept = db[Risk::Findings::TABLE].where(pattern: "passed_along", kind: "buyer", value: id).first
  def attempt(**given) = Risk::Attempt.build(operation: "transfer", at: Time.now, amount: 100, **given)
  def about(**given) = described_class.about(attempt(**given)).keys

  describe "keeping" do
    it "keeps one row, the latest, however often and in whatever order it hears" do
      latest = message(evidence: { "amount" => 2 })
      expect([latest, message(seen_at: now - 5), message].map { keep(it) }).to eq([1, 0, 0])
      expect(kept[:seen_at]).to be_within(0.01).of(now)
      expect(JSON.parse(kept[:evidence])).to eq("amount" => 2)
    end

    it "takes the latest of a batch that has the same one many times" do
      expect(keep(*Array.new(5) { |n| message(seen_at: now - n) }.shuffle)).to eq(1)
      expect(kept[:seen_at]).to be_within(0.01).of(now)
    end

    it "calls anything else unreadable" do
      wrong = ["", "{}", "[]", "null", "nonsense", message(kind: "shop"), message(evidence: [1]), message(value: 5),
               message.sub(/"seen_at":\d+/, '"seen_at":"soon"')]
      wrong.each { |json| expect { Risk::Findings::Found.parse(json) }.to raise_error(Risk::Findings::Unreadable), json }
    end
  end

  describe "what a check hears" do
    it "is about the sender and the recipient, until it ends" do
      keep(message)
      expect(about(buyer_id: id)).to eq(["passed_along"])
      expect(about(counterparty_id: id)).to eq(["passed_along"])
      expect(about(buyer_id: SecureRandom.uuid)).to be_empty
      expect(described_class.about(attempt(buyer_id: id).with(at: now + 3601))).to be_empty
    end

    it "leaves out what has ended" do
      keep(message(seen_at: now - 7200))
      expect(about(buyer_id: id)).to be_empty
    end

    it "is about a network" do
      keep(message(pattern: "takeover_spree", kind: "address"))
      expect(about(address_key: id)).to eq(["takeover_network"])
    end

    it "is about guests who pay about as much as is being tried, on the shops' pages" do
      currency = "XTS"
      keep(message(pattern: "testing_wave", kind: "guests", value: currency))
      guest = { operation: "card_payment", currency:, amount: 400 }
      expect(about(**guest)).to eq(["testing_wave"])
      expect(about(**guest, amount: 401)).to be_empty
      expect(about(**guest, buyer_id: id)).to be_empty
      expect(about(**guest, sale_id: id)).to be_empty
      expect(about(**guest, through_api: true)).to be_empty
      expect(about(**guest, currency: "USD")).to be_empty
    ensure
      db[Risk::Findings::TABLE].where(pattern: "testing_wave", kind: "guests", value: currency).delete
    end

    it "is read once for many checks, and the last known goes on when it cannot be read" do
      keep(message)
      expect(about(buyer_id: id)).to eq(["passed_along"])
      allow(Risk::Db).to receive(:connection).and_raise(Sequel::DatabaseError, "gone")
      expect(about(buyer_id: id)).to eq(["passed_along"])
      expect(Risk::Db).not_to have_received(:connection)
      described_class.forget!
      allow(Risk.observer).to receive(:failed)
      expect(about(buyer_id: id)).to eq(["passed_along"])
      expect(Risk.observer).to have_received(:failed)
    end
  end

  describe "with real money" do
    around { |example| Risk.with_mode("enforce") { example.run } }
    after { Risk.flush }

    let(:sender) { new_wallet(balance: 500_00) }
    let(:friend) { new_wallet }

    def send_money
      Wallet.transfer(db, actor: "spec", key: SecureRandom.uuid, from_wallet_id: sender, to_wallet_id: friend, amount: usd(60_00))
    end

    it "stops money from going further along a chain, and says why" do
      send_money
      keep(message(value: owner_of(friend)))
      expect { send_money }.to raise_error(Risk::Refused) { expect(it.code).to eq("under_review") }
      expect(balance_of(friend)).to eq(60_00)
      review = db[Risk::Reviews::TABLE].where(subject: "transfer:#{owner_of(sender)}:#{owner_of(friend)}").first
      expect(review[:status]).to eq("OPEN")
      expect(JSON.parse(review[:reasons]).map { it["rule"] }).to include("passed_along")
    end

    it "lets a payment to a shop through" do
      keep(message(value: owner_of(sender)))
      order = new_order(new_merchant, 20_00)
      Payments.pay_with_wallet(db, actor: "spec", key: SecureRandom.uuid, order_id: order, wallet_id: sender)
      expect(balance_of(sender)).to eq(480_00)
    end
  end

  describe "taking them from Kafka" do
    def consume(*payloads)
      consumer = Jwallet::Core::FindingsConsumer.new
      messages = payloads.each_with_index.map { |raw_payload, offset| Struct.new(:raw_payload, :offset).new(raw_payload, offset) }
      allow(consumer).to receive(:messages).and_return(messages)
      consumer.consume
    end

    it "skips what it cannot read and keeps the rest" do
      consume("nonsense", message, nil, message(seen_at: now + 1))
      expect(kept[:seen_at]).to be_within(0.01).of(now + 1)
    end

    it "does not swallow the database's errors, so that Karafka tries again" do
      allow(described_class).to receive(:keep).and_raise(Sequel::DatabaseError)
      expect { consume(message) }.to raise_error(Sequel::DatabaseError)
    end
  end
end
