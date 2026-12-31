# frozen_string_literal: true

# At most one cluster is open for a shop, whoever stops halfway, wakes up late
# or steps in. proofs/Moves.tla has every order; these are the real rows.
RSpec.describe Placement::Gate, :db do
  subject(:gate) { described_class.new(db, merchant) }

  before { skip "SECOND_DATABASE_URL is not set (test/move/README.md)" if ENV["SECOND_DATABASE_URL"].to_s.empty? }

  let!(:merchant) { new_merchant }
  let(:clusters) { Placement::Clusters.all(db) }
  let(:home) { clusters.first }
  let(:second) { clusters.last }

  def import(at: home.db.get(Placement::Clusters::NOW))
    copy = Placement::Copy.new(second.db, Placement::Clusters.own(db), merchant)
    copy.import(at) { Placement::Import.new(db, copy, at:).call }
  end

  def open_on = clusters.select { gate.state(it).first }.map(&:name)

  it "opens the new side only while the switch stands" do
    import
    gate.close(home, to: second, version: 1)
    expect(open_on).to eq([])
    expect(gate.undo).to eq("home")
    expect { gate.open(second, version: 1) }.to raise_error(described_class::Refused)
    expect(open_on).to eq(["home"])
  end

  it "is undone by many at once, or not at all, while the mover opens the new side" do
    import
    8.times do
      from, to = open_on == ["home"] ? [home, second] : [second, home]
      version = gate.next_version(home, second)
      gate.close(from, to:, version:)
      attempts = Array.new(5) { -> { gate.undo } } << -> { gate.open(to, version:) }
      race(6) { |i| attempts[i].call }
      gate.undo
      expect(open_on.size).to eq(1)
    end
  end

  it "does not close twice with one number" do
    import
    gate.close(home, to: second, version: 1)
    gate.undo
    expect { gate.close(home, to: second, version: 1) }.to raise_error(described_class::Refused)
    expect(open_on).to eq(["home"])
  end

  it "keeps a mover that slept through a switch from writing to the shop" do
    asleep = home.db.get(Placement::Clusters::NOW)
    copy = Placement::Copy.new(second.db, Placement::Clusters.own(db), merchant)
    overtaken = raise_error(Placement::Overtaken)
    expect { copy.import(asleep) { import and Placement::Import.new(db, copy, at: asleep).call } }.to overtaken

    through = copy.through("sales")
    gate.close(home, to: second, version: 1)
    gate.open(second, version: 1)
    row = { "id" => merchant, "status" => "ACTIVE" }
    expect do
      copy.apply("sales", from: through, through: "#{through.to_i + 1}.0", changes: { "orders.orders" => { written: [row] } })
    end
      .to overtaken
    expect(open_on).to eq(["second"])
  end
end
