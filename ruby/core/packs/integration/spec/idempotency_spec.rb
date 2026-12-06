# frozen_string_literal: true

RSpec.describe Idempotency, :db do
  def run(key, params, &)
    Jwallet::Shared::Db.transaction(db) do
      described_class.run(db, actor: "spec", operation: "spec.op", key:, params:, &)
    end
  end

  let(:key) { SecureRandom.uuid }

  it "runs the effect once and replays the stored response" do
    runs = 0
    first = run(key, { amount: 1 }) do
      runs += 1
      { "id" => "a" }
    end
    second = run(key, { amount: 1 }) do
      runs += 1
      { "id" => "b" }
    end
    expect([first, second]).to eq([{ "id" => "a" }, { "id" => "a" }])
    expect(runs).to eq(1)
  end

  it "treats parameter order as irrelevant" do
    run(key, { a: 1, b: 2 }) { { "ok" => true } }
    expect(run(key, { b: 2, a: 1 }) { raise "must not run" }).to eq({ "ok" => true })
  end

  it "rejects the same key with different parameters" do
    run(key, { amount: 1 }) { {} }
    expect { run(key, { amount: 2 }) { {} } }.to raise_error(Idempotency::KeyReused)
  end

  it "releases the key when the effect fails, so it can be retried" do
    expect { run(key, { amount: 1 }) { raise ArgumentError, "declined" } }.to raise_error(ArgumentError)
    expect(run(key, { amount: 1 }) { { "retried" => true } }).to eq({ "retried" => true })
  end

  it "scopes keys by actor and operation" do
    run(key, { amount: 1 }) { { "op" => 1 } }
    other = Jwallet::Shared::Db.transaction(db) do
      described_class.run(db, actor: "spec", operation: "spec.other", key:, params: { amount: 2 }) { { "op" => 2 } }
    end
    expect(other).to eq({ "op" => 2 })
  end

  it "requires a key" do
    expect { run("", {}) { {} } }.to raise_error(ArgumentError, /key is required/)
  end
end
