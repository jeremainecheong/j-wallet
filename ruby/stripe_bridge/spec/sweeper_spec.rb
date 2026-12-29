# frozen_string_literal: true

require_relative "spec_helper"

RSpec.describe Jwallet::StripeBridge::Sweeper do
  it "re-dispatches unapplied events and keeps going past a failure" do
    events = %w[evt_1 evt_2 evt_3].map do |id|
      Jwallet::StripeBridge::StoredEvent.new(stripe_event_id: id, type: "t", stripe_object_id: "o", account: nil,
                                             object: {})
    end
    store = instance_double(Jwallet::StripeBridge::EventStore, unapplied: events, dispatched: 1)
    dispatcher = instance_double(Jwallet::StripeBridge::Dispatcher)
    allow(dispatcher).to receive(:dispatch) { |e| e.stripe_event_id == "evt_2" ? raise("boom") : true }
    sweeper = described_class.new(store:, dispatcher:, logger: Logger.new(File::NULL))
    expect(sweeper.sweep_once).to eq(2)
    # Failed or not, each try counts, so the next one waits longer.
    expect(store).to have_received(:dispatched).exactly(3).times
  end
end
