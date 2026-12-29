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

  describe ".settle" do
    # The attributes a refusal is rebuilt from.
    let(:declined) do
      stub_const("Declined", Class.new(StandardError) do
        attr_reader :account

        def initialize(account)
          @account = account
          super("not enough money in #{account}")
        end
      end)
    end

    def settle(params = { amount: 1 }, &)
      described_class.settle(db, actor: "spec", operation: "spec.op", key:, params:, refusals: { declined => %i[account] }, &)
    end

    it "makes a refusal final: a copy that arrives later gets the same no, though it could now succeed" do
      expect { settle { raise declined, "a1" } }.to raise_error(declined, "not enough money in a1")
      expect { settle { { "moved" => true } } }.to raise_error(declined) { |e| expect(e.account).to eq("a1") }
      expect { settle({ amount: 2 }) { {} } }.to raise_error(Idempotency::KeyReused)
    end

    it "gives the success of a copy that finished while this one was being refused" do
      result = settle do
        # Another connection commits the same request between this refusal and its record.
        db.after_rollback { Thread.new { run(key, { amount: 1 }) { { "moved" => 1 } } }.join }
        raise declined, "a1"
      end
      expect(result).to eq({ "moved" => 1 })
    end

    it "leaves the key free when the request failed rather than being refused" do
      expect { settle { raise ArgumentError, "broken" } }.to raise_error(ArgumentError)
      expect(settle { { "ok" => 1 } }).to eq({ "ok" => 1 })
      expect(settle { raise "must not run" }).to eq({ "ok" => 1 })
    end
  end
end
