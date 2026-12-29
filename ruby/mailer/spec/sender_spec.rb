# frozen_string_literal: true

require_relative "spec_helper"

RSpec.describe Jwallet::Mailer::Sender, :db do
  # Answers each delivery with the next outcome: a message id, or an error to raise.
  let(:provider_class) do
    Struct.new(:outcomes, :window, :delivered) do
      def name = "fake"
      def external? = false
      def idempotency_window = window

      def deliver(message)
        delivered << message
        outcome = outcomes.shift || "msg_#{delivered.size}"
        outcome.is_a?(Exception) ? raise(outcome) : outcome
      end
    end
  end
  let(:outcomes) { [] }
  let(:provider) { provider_class.new(outcomes, 3600, []) }
  let(:sender) { described_class.new(db:, config:, provider:) }

  def status(id) = queue.where(id:).get(:status)

  it "sends what is due and erases its secrets" do
    id = enqueue(template: "sign_in_code", secrets: { code: "481920" })
    sender.work_once
    expect(provider.delivered.first).to have_attributes(id:, to: "ana@example.com", subject: "481920 is your jwallet code")
    expect(queue.where(id:).first).to include(status: "SENT", secrets: nil, provider_message_id: "msg_1")
    expect(sender.work_once).to eq(0)
  end

  it "sends codes before receipts" do
    enqueue(template: "money_sent", data: Jwallet::Mailer::Samples::DATA["money_sent"])
    enqueue(template: "sign_in_code", secrets: { code: "111111" })
    sender.work_once
    expect(provider.delivered.map(&:subject).first).to start_with("111111")
  end

  it "never sends one email from two senders" do
    ids = Array.new(20) { enqueue }
    Array.new(4) { Thread.new { 5.times { described_class.new(db:, config:, provider:).work_once } } }.each(&:join)
    expect(provider.delivered.map(&:id)).to match_array(ids)
  end

  it "tries again under the same key after a timeout, while the provider remembers it" do
    outcomes << Net::ReadTimeout.new
    id = enqueue
    sender.work_once
    expect(queue.where(id:).first).to include(status: "PENDING", in_doubt_since: be_a(Time))
    make_due(id)
    sender.work_once
    expect(provider.delivered.map(&:id)).to eq([id, id])
    expect(status(id)).to eq("SENT")
  end

  it "gives up rather than risk a second copy once the key is forgotten" do
    outcomes << Net::ReadTimeout.new
    id = enqueue
    sender.work_once
    queue.where(id:).update(in_doubt_since: Time.now - 7200, next_attempt_at: Time.now - 1)
    sender.work_once
    expect(provider.delivered.size).to eq(1)
    expect(status(id)).to eq("FAILED")
  end

  it "waits as long as the provider asks, with no doubt about what happened" do
    outcomes << Jwallet::Mailer::Providers::Deferred.new("slow down", retry_in: 600)
    id = enqueue
    sender.work_once
    row = queue.where(id:).first
    expect(row).to include(status: "PENDING", in_doubt_since: nil)
    expect(row[:next_attempt_at] - Time.now).to be_within(30).of(600)
  end

  it "does not retry a refused address" do
    outcomes << Jwallet::Mailer::Providers::Rejected.new("422 no such address")
    id = enqueue
    sender.work_once
    expect(queue.where(id:).first).to include(status: "FAILED", last_error: "Rejected: 422 no such address")
  end

  it "drops a code that no longer works" do
    id = enqueue(template: "sign_in_code", secrets: { code: "481920" }, expires_at: Time.now - 1)
    sender.work_once
    expect(provider.delivered).to be_empty
    expect(queue.where(id:).first).to include(status: "EXPIRED", secrets: nil)
  end

  it "ignores a late answer from a sender that lost its lease" do
    id = enqueue
    late = sender.claim.first
    make_due(id)
    sender.work_once
    sender.handle(late)
    expect(queue.where(id:).first).to include(status: "SENT", provider_message_id: "msg_1")
  end

  it "mails only allowed addresses through a real provider" do
    allow(provider).to receive(:external?).and_return(true)
    blocked = enqueue(to: "stranger@example.com")
    allowed = enqueue(to: "me@allowed.example")
    described_class.new(db:, config: config(allowed: ["@allowed.example"]), provider:).work_once
    expect([status(blocked), status(allowed)]).to eq(%w[FAILED SENT])
  end

  it "delivers to the demo inbox once" do
    message = Jwallet::Mailer.render("welcome", {}, id: SecureRandom.uuid, to: "ana@example.com")
    inbox = Jwallet::Mailer::Providers::Inbox.new(db)
    2.times { inbox.deliver(message) }
    list = Jwallet::Mailer::DemoInbox.list(db, recipient: " Ana@example.com ")
    expect(list.map { it[:subject] }).to eq(["Welcome to jwallet"])
    expect(Jwallet::Mailer::DemoInbox.find(db, message.id)[:html]).to include("Your wallet is open")
  end
end
