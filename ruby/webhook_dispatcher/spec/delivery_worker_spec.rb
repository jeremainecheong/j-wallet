# frozen_string_literal: true

# Records requests and answers with queued results, then 200.
FakeSender = Struct.new(:sent, :responses) do
  def post(url, body, headers)
    sent << { url:, body:, headers: }
    responses.shift || Jwallet::WebhookDispatcher::HttpSender::Result.new(status: 200, body: "ok", error: nil, duration_ms: 3)
  end
end

RSpec.describe Jwallet::WebhookDispatcher::DeliveryWorker, :db do
  let(:merchant_id) { new_merchant }
  let(:endpoint) { new_endpoint(merchant_id:) }
  let(:event) { outbox_event(merchant_id:) }
  let(:sent) { [] }
  let(:responses) { [] }
  let(:policy) { wd::RetryPolicy.new(max_attempts: 3, base_delay: 60.0, max_delay: 600.0) }
  let(:worker) { described_class.new(db:, config: test_config(retry_policy: policy), sender:, logger: Logger.new(File::NULL)) }
  let(:sender) { FakeSender.new(sent, responses) }

  def failure(status = 500) = wd::HttpSender::Result.new(status:, body: "nope", error: nil, duration_ms: 5)

  before do
    endpoint
    wd::Fanout.call(db, event)
  end

  def running_worker(sender: self.sender, **settings)
    described_class.new(db:, config: test_config(retry_policy: policy, poll_interval: 0.01, **settings),
                        sender:, logger: Logger.new(File::NULL))
  end

  # Runs the worker in the background for the length of the block, which
  # should return true once it has seen what it waits for.
  def run_until(worker)
    thread = Thread.new { worker.run }
    Timeout.timeout(10) { sleep(0.01) until yield }
  ensure
    worker.stop
    raise "the worker did not stop" unless thread.join(10)
  end

  # A claim skips rows whose last writer has committed but whose locks
  # CockroachDB is still releasing (a millisecond or so), and gets them on the
  # next poll. A plain read waits for that, so specs can claim right away.
  def settle = db[wd::Tables::DELIVERIES].select_map(:status)

  def work_once
    settle
    worker.work_once
  end

  def claim_now
    settle
    worker.claim(10)
  end

  it "finds a delivery that appeared behind where it had got to" do
    claim_now
    late = outbox_event(merchant_id:)
    wd::Fanout.call(db, late)
    db[wd::Tables::DELIVERIES].where(event_id: late.event_id).update(next_attempt_at: Sequel.lit("now() - INTERVAL '1 hour'"))

    run_until(worker) { sent.any? }
    expect(delivery(late.event_id, endpoint["id"])).to include(status: "SUCCEEDED")
  end

  it "keeps running after a claim fails, for example while CockroachDB restarts" do
    w = running_worker(concurrency: 1)
    calls = 0
    allow(w).to receive(:claim).and_wrap_original do |claim, *args, **options|
      calls += 1
      raise Sequel::DatabaseDisconnectError, "server closed the connection" if calls == 1

      claim.call(*args, **options)
    end
    run_until(w) { sent.any? }
    expect(delivery(event.event_id, endpoint["id"])).to include(status: "SUCCEEDED", attempts: 1)
  end

  it "keeps a sending thread alive when an outcome cannot be recorded" do
    second = outbox_event(merchant_id:)
    w = running_worker(concurrency: 1)
    calls = 0
    allow(w).to receive(:deliver).and_wrap_original do |deliver, claim|
      calls += 1
      raise Sequel::DatabaseDisconnectError, "server closed the connection" if calls == 1

      deliver.call(claim)
    end
    wd::Fanout.call(db, second)
    run_until(w) { sent.any? }
    states = db[wd::Tables::DELIVERIES].where(endpoint_id: endpoint["id"]).select_order_map(:status)
    expect(states).to eq(%w[PENDING SUCCEEDED]) # the first waits for its lease to end
  end

  it "sends to other merchants while one merchant's server hangs" do
    12.times { wd::Fanout.call(db, outbox_event(merchant_id:)) }
    other = new_endpoint(url: "https://quick.example/hooks")
    hang = Queue.new
    slow = endpoint["url"]
    hanging = Object.new
    hanging.define_singleton_method(:post) do |url, _body, _headers|
      hang.pop if url == slow
      Jwallet::WebhookDispatcher::HttpSender::Result.new(status: 200, body: "ok", error: nil, duration_ms: 1)
    end
    w = running_worker(sender: hanging, concurrency: 8, batch_size: 2)
    wd::Fanout.call(db, outbox_event(merchant_id: other["merchant_id"]))
    run_until(w) do
      done = db[wd::Tables::DELIVERIES].where(endpoint_id: other["id"]).get(:status) == "SUCCEEDED"
      hang.close if done # let the slow server answer so the worker can stop
      done
    end
    expect(db[wd::Tables::DELIVERIES].where(endpoint_id: endpoint["id"], attempts: 1).count).to be < 8
  end

  it "sends a signed request and records the success" do
    expect(work_once).to eq(1)

    request = only(sent)
    expect(request[:url]).to eq(endpoint["url"])
    expect(request[:headers]).to include("JWallet-Event-Id" => event.event_id, "JWallet-Delivery-Attempt" => "1")
    expect(wd::Signature.verify!(request[:body], request[:headers]["JWallet-Signature"], endpoint["secret"])).to be(true)
    expect(delivery(event.event_id, endpoint["id"])).to include(status: "SUCCEEDED", attempts: 1, last_response_status: 200)
    expect(only(attempts_for(event.event_id,
                             endpoint["id"]))).to include(outcome: "SUCCEEDED", trigger: "AUTOMATIC", response_body: "ok")
    expect(work_once).to eq(0)
  end

  it "retries failures with backoff, then gives up after max_attempts" do
    responses.push(failure(500), failure(503), failure(404))

    expect(work_once).to eq(1)
    row = delivery(event.event_id, endpoint["id"])
    expect(row).to include(status: "PENDING", attempts: 1, last_error: "HTTP 500")
    expect(row[:next_attempt_at]).to be > Time.now + 25
    expect(work_once).to eq(0) # not due yet

    make_due
    work_once
    make_due
    work_once
    expect(delivery(event.event_id, endpoint["id"])).to include(status: "FAILED", attempts: 3, last_response_status: 404)
    expect(attempts_for(event.event_id, endpoint["id"]).map { it[:response_status] }).to eq([500, 503, 404])
    make_due
    expect(work_once).to eq(0)
  end

  it "records network errors as failed attempts" do
    responses.push(wd::HttpSender::Result.new(status: nil, body: nil, error: "Net::OpenTimeout: timed out", duration_ms: 5000))
    work_once
    expect(delivery(event.event_id, endpoint["id"])).to include(status: "PENDING", last_error: /OpenTimeout/)
  end

  it "hides a claimed delivery from other workers until its lease runs out" do
    claims = claim_now
    expect(claims.map(&:attempt)).to eq([1])
    expect(claim_now).to be_empty
    make_due # the lease ran out: the first worker is presumed dead
    expect(claim_now.map(&:attempt)).to eq([2])
  end

  it "does not let a worker that outlived its lease overwrite a newer attempt" do
    stale = only(claim_now)
    make_due
    work_once # attempt 2 succeeds
    responses.push(failure(500))
    worker.deliver(stale) # attempt 1 finally finishes, failing
    expect(delivery(event.event_id, endpoint["id"])).to include(status: "SUCCEEDED", attempts: 2)
    expect(attempts_for(event.event_id, endpoint["id"]).map { it[:attempt] }).to contain_exactly(1, 2)
  end

  it "cancels deliveries whose endpoint was disabled after the claim" do
    claim = only(claim_now)
    wd::Endpoints.disable(db, endpoint["id"])
    db[wd::Tables::DELIVERIES].where(event_id: event.event_id).update(status: "PENDING") # pretend disable raced the claim
    worker.deliver(claim)
    expect(sent).to be_empty
    expect(delivery(event.event_id, endpoint["id"])).to include(status: "CANCELLED")
  end

  describe "resend" do
    it "sends a succeeded delivery again as a RESEND attempt" do
      work_once
      wd::Resend.call(db, event_id: event.event_id, endpoint_id: endpoint["id"])
      work_once
      expect(attempts_for(event.event_id, endpoint["id"]).map { [it[:attempt], it[:trigger]] })
        .to eq([[1, "AUTOMATIC"], [2, "RESEND"]])
      expect(sent.map { it[:body] }.uniq.size).to eq(1)
    end

    it "gives a failed delivery one more try" do
      responses.push(failure, failure, failure, failure)
      3.times { make_due && work_once }
      expect(delivery(event.event_id, endpoint["id"])).to include(status: "FAILED")
      wd::Resend.call(db, event_id: event.event_id, endpoint_id: endpoint["id"])
      work_once
      expect(delivery(event.event_id, endpoint["id"])).to include(status: "FAILED", attempts: 4)
    end

    it "delivers an earlier event to an endpoint added after it" do
      late = new_endpoint(merchant_id:)
      wd::Resend.call(db, event_id: event.event_id, endpoint_id: late["id"])
      expect(delivery(event.event_id, late["id"])).to include(status: "PENDING", pending_trigger: "RESEND")
    end

    it "refuses another merchant's event and unknown ids" do
      other = new_endpoint
      expect { wd::Resend.call(db, event_id: event.event_id, endpoint_id: other["id"]) }
        .to raise_error(wd::Resend::NotAllowed, /merchant/)
      expect { wd::Resend.call(db, event_id: SecureRandom.uuid, endpoint_id: endpoint["id"]) }
        .to raise_error(wd::Endpoints::NotFound)
    end
  end

  it "reports counts and the age of the oldest pending delivery" do
    stats = wd::Stats.call(db)
    expect(stats["counts"]).to eq("PENDING" => 1)
    expect(stats["oldest_pending_age_seconds"]).to be >= 0
  end
end
