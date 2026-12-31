# frozen_string_literal: true

require "jwallet/shadow"

# Two made-up versions of a tiny core, asked what a real one was asked.
RSpec.describe Jwallet::Shadow::Trial do
  # Orders in a hash, with ids of its own, like a copy of the database.
  let(:version) do
    Class.new do
      attr_reader :names, :asked

      def initialize(orders, &change)
        @names = Jwallet::Shadow::Names.new
        @orders = orders.dup
        @change = change
        @asked = []
      end

      def ask(entry, request)
        @asked << entry.rpc
        id = @names.translate(request.respond_to?(:id) ? request.id : SecureRandom.uuid)
        amount = entry.rpc == "CreateOrder" ? (@orders[id] = request.amount.amount_minor) : @orders[id]
        return Jwallet::Shadow::Answer.refused(5, "resource_missing", "no order #{id}") unless amount

        amount = @change.call(amount) if @change
        order = V1::Order.new(id:, amount: V1::Money.new(amount_minor: amount, currency: "USD"))
        Jwallet::Shadow::Answer.said(
          entry.rpc == "CreateOrder" ? V1::CreateOrderResponse.new(order:) : V1::GetOrderResponse.new(order:), 1.0
        )
      end
    end
  end
  let(:known) { SecureRandom.uuid }
  let(:orders) { { known => 500 } }

  before { stub_const("V1", Jwallet::Core::V1) }

  def entry(rpc, request, response: nil, refusal: nil)
    V1::TapeEntry.new(service: "jwallet.core.v1.OrdersService", rpc:, caller: "edge_api", request: request.to_proto,
                      response: response.to_h.empty? ? "" : response.to_proto, refusal:)
  end

  def order(id, amount_minor) = V1::Order.new(id:, amount: V1::Money.new(amount_minor:, currency: "USD"))

  def get(id, amount)
    entry("GetOrder", V1::GetOrderRequest.new(id:), response: V1::GetOrderResponse.new(order: order(id, amount)))
  end

  def create(id, amount)
    request = V1::CreateOrderRequest.new(merchant_id: known, amount: V1::Money.new(amount_minor: amount, currency: "USD"))
    entry("CreateOrder", request, response: V1::CreateOrderResponse.new(order: order(id, amount)))
  end

  def run(new, *entries)
    trial = described_class.new(old: version.new(orders), new:, workers: 2)
    entries.each { trial.add(it) }
    sleep(0.01) while trial.waiting.positive?
    trial.finish
  end

  it "finds nothing between a version and itself, and follows an order made on the way under its new names" do
    made = SecureRandom.uuid
    trial = run(version.new(orders), get(known, 500), create(made, 900), get(made, 900))
    expect(trial.results.map(&:rpc)).to eq(%w[OrdersService/GetOrder OrdersService/CreateOrder OrdersService/GetOrder])
    expect(trial.results).to all(have_attributes(differences: [], faithful: true))
  end

  it "names the call and the field when the new version answers something else, after asking a read again" do
    new = version.new(orders) { it + 1 }
    trial = run(new, get(known, 500))
    expect(trial.results.first).to have_attributes(again: true, faithful: true)
    expect(trial.results.first.differences.map(&:to_h)).to eq([{ field: "answer.order.amount.amount_minor", old: 500, new: 501 }])
    expect(new.asked).to eq(%w[GetOrder GetOrder])
  end

  it "never asks again for a change that differed" do
    new = version.new(orders) { it + 1 }
    trial = run(new, create(SecureRandom.uuid, 900))
    expect(new.asked).to eq(["CreateOrder"])
    expect(trial.differing).to eq(1)
  end

  it "compares refusals, and says when the running version answers a copy differently from its customer" do
    refusal = V1::TapeRefusal.new(code: 5, error_code: "resource_missing", message: "no order")
    gone = SecureRandom.uuid
    trial = run(version.new(orders), entry("GetOrder", V1::GetOrderRequest.new(id: gone), refusal:), get(gone, 100))
    expect(trial.results.map(&:differences)).to eq([[], []])
    expect(trial.results.map(&:faithful)).to eq([false, false])
  end

  it "asks reads that look slower again on their own, first the one side and then the other" do
    slow = version.new(orders)
    slow.define_singleton_method(:ask) { |*about| super(*about).with(ms: 50.0) }
    trial = run(slow, *Array.new(45) { get(known, 500) }, create(SecureRandom.uuid, 900)).time_again
    expect(trial.timed_again).to eq("OrdersService/GetOrder" => [[1.0, 50.0]] * described_class::SAMPLES)
    expect(run(version.new(orders), *Array.new(45) { get(known, 500) }).time_again.timed_again).to be_empty
  end

  it "lets a job that stops after some seconds go to its end, since both sides would stop at another place" do
    given = nil
    new = version.new(orders)
    new.define_singleton_method(:ask) { |entry, request| (given = request.max_seconds) && super(entry, V1::GetOrderRequest.new) }
    request = V1::RunReleasesRequest.new(currency: "USD", max_seconds: 10)
    run(new, V1::TapeEntry.new(service: "jwallet.core.v1.FundsService", rpc: "RunReleases", request: request.to_proto))
    expect(given).to eq(0)
  end

  it "leaves out what the running core was too busy to answer, and calls it does not know" do
    busy = V1::TapeRefusal.new(code: 14, error_code: "", message: "try again")
    trial = run(version.new(orders), entry("GetOrder", V1::GetOrderRequest.new(id: known), refusal: busy),
                V1::TapeEntry.new(service: "jwallet.core.v1.GoneService", rpc: "Ask"))
    expect(trial.results).to be_empty
    expect(trial.skipped.values).to eq([1, 1])
  end
end
