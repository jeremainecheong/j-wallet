# frozen_string_literal: true

require "jwallet/shared"
require_relative "spec_helper"
require_relative "../lib/jwallet/stripe_bridge/event_backfill"

# Runs against a real CockroachDB with migrations applied (CI sets DATABASE_URL).
RSpec.describe Jwallet::StripeBridge::EventBackfill, :db do
  subject(:backfill) { described_class.new(db:, store:, dispatcher:, client:, logger: Logger.new(File::NULL)) }

  let(:db) { Jwallet::Shared::Db.connect }
  let(:store) { Jwallet::StripeBridge::EventStore.new(db) }
  let(:dispatched) { [] }
  let(:dispatcher) { instance_double(Jwallet::StripeBridge::Dispatcher) }
  let(:events) { instance_double(Stripe::EventService) }
  let(:client) { instance_double(Stripe::StripeClient, v1: instance_double(Stripe::V1Services, events:)) }
  let(:progress) { db[Sequel[:integration][:stripe_event_backfills]] }
  let(:now) { Time.at(1_800_000_000) }

  before { allow(dispatcher).to receive(:dispatch) { |stored| dispatched << stored.stripe_event_id } }

  # The stack may be running a sweeper on the same database: put its progress back.
  around do |example|
    kept = progress.all
    progress.delete
    example.run
  ensure
    progress.delete
    progress.multi_insert(kept)
    db.disconnect
  end

  def event(type, id: "evt_#{SecureRandom.hex(8)}")
    Stripe::Event.construct_from({ id:, object: "event", type:, data: { object: { id: "obj_1", metadata: {} } } })
  end

  # Stripe's answer: newest first, in pages.
  def stripe_lists(*pages)
    page = Struct.new(:data, :next_page)
    first = pages.reverse.reduce(page.new([])) { |following, data| page.new(data, following) }
    allow(events).to receive(:list).and_return(first)
  end

  it "stores and dispatches only what never arrived, oldest first" do
    newest, arrived, oldest = %w[refund.updated payment_intent.succeeded charge.dispute.created].map { event(it) }
    ignored = event("balance.available")
    store.record(Jwallet::StripeBridge::StoredEvent.from_stripe(arrived), payload: JSON.generate(arrived.to_hash))
    stripe_lists([newest, ignored, arrived], [oldest])

    expect(backfill.run_once(now:)).to eq(2)
    expect(dispatched).to eq([oldest.id, newest.id])
    stored = db[Sequel[:integration][:stripe_events]].where(stripe_event_id: [oldest.id, arrived.id])
    expect(stored.select_hash(:stripe_event_id, :source))
      .to eq(oldest.id => "backfill", arrived.id => "webhook")
    expect(backfill.run_once(now:)).to eq(0)
  end

  it "looks back three days at first, then continues from the last run with an hour's overlap" do
    stripe_lists
    backfill.run_once(now:)
    backfill.run_once(now: now + 900)

    through = now.to_i - 300
    expect(events).to have_received(:list).with({ created: { gte: through - 262_800, lte: through }, limit: 100 }).ordered
    expect(events).to have_received(:list).with({ created: { gte: through - 3600, lte: through + 900 }, limit: 100 }).ordered
  end

  it "checks the same stretch again after a run that Stripe cut short" do
    allow(events).to receive(:list).and_raise(Stripe::APIConnectionError.new("down"))
    expect { backfill.run_once(now:) }.to raise_error(Stripe::APIConnectionError)
    expect(progress.count).to eq(0)
  end

  it "keeps an event it could not dispatch, for the sweeper" do
    missed = event("payment_intent.succeeded")
    stripe_lists([missed])
    allow(dispatcher).to receive(:dispatch).and_raise("temporal is down")

    expect(backfill.run_once(now:)).to eq(1)
    expect(store.known([missed.id])).to eq([missed.id])
  end
end
