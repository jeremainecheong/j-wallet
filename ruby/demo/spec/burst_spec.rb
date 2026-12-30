# frozen_string_literal: true

RSpec.describe Jwallet::Demo::Burst do
  let(:people) { instance_double(described_class::People, account_ids: [], balances: []) }
  let(:db) { instance_double(Sequel::Database, get: Time.now) }
  let(:watcher) { instance_double(described_class::Watcher, run: nil, finish: nil, samples: [], lowest: 0) }
  let(:proof) { instance_double(described_class::Proof, call: []) }
  let(:lines) { [] }

  before do
    allow(described_class::Watcher).to receive_messages(new: watcher, usual: 1.0)
    allow(described_class::Proof).to receive(:new).and_return(proof)
  end

  def burst(trouble, size: 100)
    asked = { size:, trouble:, rng: Random.new(7), log: ->(line) { lines << line } }
    described_class.new(db:, onlooker: db, people:, bystander: "w", **asked).tap(&:run)
  end

  # What core does: the same key gets the same answer.
  def core(answers = {}, lock = Mutex.new)
    lambda do |*, key:|
      lock.synchronize { answers[key] ||= { "transfer_id" => key, "journal_id" => "j" } }
    end
  end

  it "sends lost payments again under the same key, and counts each once" do
    allow(people).to receive(:pay, &core)
    done = burst("lost")
    figures = done.progress[:figures]
    expect(figures).to include(paid: 100, mixed_up: 0, failed: 0)
    expect(figures[:repeats]).to be > 10
    expect(figures[:sent]).to eq(100 + figures[:repeats])
    expect(done).to be_right
  end

  it "notices when a repeated payment gets a different answer" do
    allow(people).to receive(:pay) { { "transfer_id" => SecureRandom.uuid, "journal_id" => "j" } }
    done = burst("lost")
    expect(done.progress[:figures][:mixed_up]).to be > 10
    expect(done).not_to be_right
  end

  it "takes no for an answer, and tries again when there was none" do
    seen = Hash.new(0)
    allow(people).to receive(:pay) do |*, key:|
      raise Ledger::InsufficientFunds, "a" if key.end_with?("1")
      raise Sequel::DatabaseError, "gone" if (seen[key] += 1) == 1 && key.end_with?("2")

      { "transfer_id" => key, "journal_id" => "j" }
    end
    expect(burst("none").progress[:figures]).to include(paid: 90, declined: 10, failed: 0)
  end

  it "tells only what is new, and sums itself up in one line" do
    allow(people).to receive(:pay, &core)
    done = burst("none")
    expect(done.progress(answers: 97)[:answers].size).to eq(3)
    expect(lines).to contain_exactly(a_string_matching(/\Acanonical-burst-line id=\w+ size=100 trouble=none .*paid=100/))
  end

  it "reads percentiles off the list, exactly" do
    list = (1..200).map(&:to_f)
    expect([0.5, 0.95, 0.99].map { described_class.percentile(list, it) }).to eq([100.0, 190.0, 198.0])
    expect(described_class.percentile([], 0.5)).to be_nil
  end
end
