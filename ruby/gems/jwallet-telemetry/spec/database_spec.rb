# frozen_string_literal: true

RSpec.describe Jwallet::Telemetry::Database do
  before { described_class.install! }

  after do
    Jwallet::Shared::Db.observer = nil
    Jwallet::Shared::DbLogin.listener = nil
    Jwallet::Shared::Outbox.trace_context = nil
    Jwallet::Shared::Outbox.on_held = nil
  end

  # Fails with a serialization conflict the first `conflicts` times.
  def database(conflicts:)
    Class.new do
      define_method(:in_transaction?) { false }
      define_method(:transaction) do |&block|
        raise Sequel::SerializationFailure, "restart transaction" if (conflicts -= 1) >= 0

        block.call
      end
    end.new
  end

  def transact(db) = Jwallet::Shared::Db.transaction(db, sleeper: ->(_) {}) { :done }

  it "says when the database login ends, and counts the times that Vault gave no new one" do
    metrics = Jwallet::Telemetry::Metrics
    login = Jwallet::Shared::DbLogin::Login.new(user: "core-1", password: "secret", token: "t", replace_at: Time.now,
                                                expires_at: Time.at(1_900_000_000))
    expect(Jwallet::Shared::DbLogin.listener).to be(described_class::Login)
    described_class::Login.replaced(login)
    expect(metrics::DB_LOGIN_EXPIRES.get).to eq(1_900_000_000)
    expect { Jwallet::Shared::DbLogin.listener.failed(IOError.new("away")) }.to change(metrics::DB_LOGIN_FAILURES, :get).by(1)
  end

  it "records retries on one span per transaction" do
    before = Jwallet::Telemetry::Metrics::DB_RETRIES.get
    result = Jwallet::Telemetry::Tracing.in_span("request") { transact(database(conflicts: 2)) }
    span = SPANS.finished_spans.find { |s| s.name == "db transaction" }
    expect(result).to eq(:done)
    expect(span.events.size).to eq(2)
    expect(Jwallet::Telemetry::Metrics::DB_RETRIES.get).to eq(before + 2)
  end

  it "counts a transaction that was given up on" do
    before = Jwallet::Telemetry::Metrics::DB_EXHAUSTED.get
    expect { transact(database(conflicts: 99)) }.to raise_error(Jwallet::Shared::Db::RetriesExhausted)
    expect(Jwallet::Telemetry::Metrics::DB_EXHAUSTED.get).to eq(before + 1)
  end

  it "gives outbox events the current trace, and none outside one" do
    header, context = Jwallet::Telemetry::Tracing.in_span("request") { |span| [Jwallet::Shared::Outbox.traceparent, span.context] }
    expect(header).to eq("00-#{context.hex_trace_id}-#{context.hex_span_id}-01")
    expect(Jwallet::Shared::Outbox.traceparent).to be_nil
  end

  it "counts an event that was held, and logs what is wrong with it" do
    held = -> { Jwallet::Telemetry::Metrics::EVENTS_HELD.get(labels: { event_type: "order.paid" }) }
    before = held.call
    allow(Jwallet::Telemetry.logger).to receive(:error)
    Jwallet::Shared::Outbox.on_held.call(topic: "jwallet.payments.v1", event_type: "order.paid",
                                         problems: ["/a is missing", "/b is missing"])
    expect(held.call).to eq(before + 1)
    expect(Jwallet::Telemetry.logger).to have_received(:error)
      .with(hash_including(event: "outbox.event_held", event_type: "order.paid", problems: "/a is missing; /b is missing"))
  end
end
