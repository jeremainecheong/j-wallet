# frozen_string_literal: true

RSpec.describe Features, :db do
  let(:shop) { new_merchant }
  let(:token) { staff("OPERATOR") }
  let(:ours) { db[Features::CHANGES].where(key: "deals") }

  def staff(role)
    id = Operators.create(db, email: "ops-#{SecureRandom.hex(6)}@example.com", name: "Nadia", role:, actor: "spec")
                  .fetch("operator_id")
    Operators.open_session(db, operator_id: id, via: "spec").fetch("token")
  end

  def press(action, token: self.token, key: "deals", **) = Features.change(db, token:, key:, action:, **)

  after { reset_features }

  it "gives a feature to one shop first, then to everybody, and takes it away at once" do
    other = new_merchant
    press("PERCENTAGE", percentage: 0)
    expect(described_class).not_to be_on("deals", shop)
    press("SHOP_ON", merchant_id: shop)
    expect([shop, other].map { described_class.on?("deals", it) }).to eq([true, false])
    press("PERCENTAGE", percentage: 100)
    expect(described_class).to be_on("deals", other)
    press("STOP")
    expect([shop, other].map { described_class.on?("deals", it) }).to eq([false, false])
    press("START")
    expect(described_class).to be_on("deals", other)
  end

  it "keeps who changed what, once, there and in the audit log" do
    press("SHOP_OFF", merchant_id: shop, note: "They asked")
    2.times { press("STOP") }
    page = press("STOP", token: staff("ADMIN"))
    expect(page.changes.first(2)).to match([have_attributes(action: "STOP", by: "Nadia"),
                                            have_attributes(action: "SHOP_OFF", shop_name: "Spec Shop", note: "They asked")])
    expect(ours.where(action: "STOP", created_at: page.changes.first.created_at..).count).to eq(1)
    expect(db[Audit::EVENTS].where(target: "feature:deals", action: "feature.shop_off").reverse(:occurred_at).get(:details).to_s)
      .to include(shop)
    expect(page.shops).to eq([Features::Desk::Shop.new(merchant_id: shop, name: "Spec Shop", mode: "TEST", enabled: false)])
  end

  it "lets those who only look, look" do
    viewer = staff("VIEWER")
    expect(described_class.open(db, token: viewer, key: "deals").may_act).to be(false)
    expect { press("STOP", token: viewer) }.to raise_error(Features::NotAllowed)
    expect(described_class).to be_on("deals", shop)
    expect { described_class.list(db, token: "nobody") }.to raise_error(Operators::Unauthenticated)
  end

  it "does not turn more on from a page that is out of date, and always turns off" do
    version = described_class.open(db, token:, key: "deals").entry.switch.version
    press("PERCENTAGE", percentage: 10, version:)
    expect { press("PERCENTAGE", percentage: 100, version:) }.to raise_error(Features::Changed)
    press("STOP", version:)
    expect { press("START", version:) }.to raise_error(Features::Changed)
    # The same again is not a disagreement.
    expect { press("PERCENTAGE", percentage: 10, version:) }.not_to raise_error
  end

  it "refuses what makes no sense" do
    expect { press("PERCENTAGE", percentage: 101) }.to raise_error(Features::InvalidRequest)
    expect { press("PERCENTAGE") }.to raise_error(Features::InvalidRequest)
    expect { press("BREAK") }.to raise_error(Features::InvalidRequest)
    expect { press("STOP", key: "teleport") }.to raise_error(Features::NotFound)
    expect { press("SHOP_ON", merchant_id: SecureRandom.uuid) }.to raise_error(Merchants::NotFound)
    expect { described_class.on?("teleport", shop) }.to raise_error(KeyError)
  end

  it "says for one shop what it has and why" do
    press("SHOP_OFF", merchant_id: shop)
    press("STOP", key: "invoices")
    entries, = described_class.list(db, token:, merchant_id: shop)
    about = entries.to_h { [it.feature.key, [it.on, it.because]] }
    expect(about).to include("deals" => [false, "shop"], "invoices" => [false, "stopped"], "discounts" => [true, "percentage"])
    expect(described_class.missing(shop).map(&:key)).to eq(%w[deals invoices])
  end

  it "keeps everybody's changes when they come at the same moment" do
    all = Array.new(12) { new_merchant }
    token
    expect(race(12) { press("SHOP_OFF", merchant_id: all[it]) }.grep(StandardError)).to be_empty
    expect(described_class.open(db, token:, key: "deals").shops.map(&:merchant_id)).to match_array(all)
  end

  describe Features::Live do
    it "stays with what it last knew while the database is away" do
      press("STOP")
      allow(described_class).to receive(:db).and_raise(Sequel::DatabaseConnectionError)
      described_class.instance_variable_set(:@read_at, 0)
      expect(Features).not_to be_on("deals", "x")
      allow(described_class).to receive(:db).and_call_original
    end

    it "does not guess when it never knew" do
      described_class.instance_variable_set(:@snapshot, nil)
      allow(described_class).to receive(:db).and_raise(Sequel::DatabaseConnectionError)
      expect { Features.on?("deals", "x") }.to raise_error(Sequel::DatabaseConnectionError)
      allow(described_class).to receive(:db).and_call_original
    end

    it "hears of a change that another process made, within a second" do
      described_class.watch!
      thread = described_class.instance_variable_get(:@thread)
      allow(described_class).to receive(:refresh).and_wrap_original do |real|
        real.call if Thread.current == thread
      end
      press("STOP")
      sleep(1)
      expect(Features).not_to be_on("deals", shop)
    ensure
      thread&.kill
      allow(described_class).to receive(:refresh).and_call_original
      described_class.instance_variable_set(:@thread, nil)
    end
  end

  describe "turning itself off" do
    def broken(shop)
      Features::Watch.request(failure: ->(_) { true }) do
        described_class.require!("deals", shop)
        raise "a bug"
      end
    rescue RuntimeError, Features::Off => e
      e.class
    end

    before { Features::Watch.forget }

    it "first loses the shop where it fails, and says so" do
      expect(Array.new(7) { broken(shop) }).to eq(([RuntimeError] * 5) + ([Features::Off] * 2))
      expect(described_class).to be_on("deals", new_merchant)
      expect(described_class.open(db, token:, key: "deals").changes.first)
        .to have_attributes(action: "SHOP_OFF", by: nil, merchant_id: shop, note: "5 requests failed within a minute")
    end

    it "is off for everybody when it fails in many places, until a person turns it on" do
      shops = Array.new(3) { new_merchant }
      6.times { broken(shops[it % 3]) }
      expect(described_class).not_to be_on("deals", shop)
      press("START")
      expect(broken(shop)).to eq(RuntimeError)
      expect(described_class).to be_on("deals", shop)
    end
  end
end
