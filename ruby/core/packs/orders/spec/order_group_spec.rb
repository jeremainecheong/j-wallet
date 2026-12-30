# frozen_string_literal: true

require "json"

RSpec.describe Orders::OrderGroup, :db do
  let(:merchant) { new_merchant }

  def request(merchant_id: merchant, key: SecureRandom.uuid, amount: 500, reference: "a")
    params = { merchant_id:, intent: "CAPTURE", amount_minor: amount, currency: "USD", merchant_reference: reference }
    described_class::Request.new(actor: "spec", key:, params:, merchant_id:, intent: "CAPTURE", amount: usd(amount),
                                 merchant_reference: reference, return_url: "", traceparent: nil)
  end

  def create(*requests) = described_class.new(db).call(requests)

  def alone(request)
    allow(Jwallet::Shared::GroupCommit).to receive(:on?).and_return(false)
    Orders.create(db, **request.to_h.slice(:actor, :key, :merchant_id, :intent, :amount, :merchant_reference, :return_url))
  end

  def written(answer)
    row = Orders.find!(db, answer["id"])
    events = db[Jwallet::Shared::Outbox::TABLE].where(partition_key: row[:id]).all
    said = events.map { JSON.parse(it[:payload]) }.each { |payload| payload["order"] = payload["order"].except("id", "created") }
    [answer.except("id", "created_at"), row.except(:id, :created_at), events.map { it.slice(:event_type, :topic) }, said]
  end

  it "writes and answers what Orders.create does for an order by itself" do
    answers = create(request, request)
    expect(answers.map { written(it) }).to all(eq(written(alone(request))))
    expect(answers.map { Orders.to_h(Orders.find!(db, it["id"])) }).to eq(answers)
  end

  it "answers each request by itself, and repeats with the first answer" do
    first = request
    created, missing, copy = create(first, request(merchant_id: SecureRandom.uuid), first.with(traceparent: "copy"))
    expect(missing).to be_a(Merchants::NotFound)
    expect(copy).to eq(:alone)
    expect(create(first, first.with(key: "k#{first.key}"))).to match([created, include("status" => "CREATED")])
    expect(alone(first)).to eq(created)
    expect(create(request(key: first.key, amount: 501)).first).to be_a(Idempotency::KeyReused)
  end

  it "leaves a shop that charges tax to the path that works out the lines" do
    allow(Merchants).to receive(:payable_or_error).and_wrap_original do |original, *args|
      original.call(*args).merge(tax_rate_id: SecureRandom.uuid)
    end
    expect(create(request)).to eq([:alone])
  end
end
