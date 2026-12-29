# frozen_string_literal: true

require_relative "spec_helper"

RSpec.describe Jwallet::Demo::StripePost do
  let(:db) { Sequel.mock(host: :postgres) }
  let(:events) do
    %w[evt_paid evt_disputed].map do |id|
      { "id" => id, "type" => "x", "created" => Time.now.to_i - 60, "data" => { "object" => { "id" => "obj" } } }
    end
  end
  let(:stripe) { instance_double(Jwallet::Demo::FakeStripe, all: events) }
  let(:post) { described_class.new(db, stripe) }

  it "files past events as applied, but not the ones still to be delivered" do
    post.file(except: ["evt_disputed"])

    filed = db.sqls.grep(/stripe_events/).join
    expect(filed).to include("applied_at", "evt_paid")
    expect(filed).not_to include("evt_disputed")
  end

  it "leaves the bridge nothing to search while history is written" do
    post.hold

    mark = db.sqls.grep(/stripe_event_backfills/).first[/'(\d{4}-[^']+)'/, 1]
    expect(Time.parse(mark)).to be > Time.now + 3600
  end
end
