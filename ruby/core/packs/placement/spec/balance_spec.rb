# frozen_string_literal: true

RSpec.describe Placement::Balance do
  def cell(name, busy) = described_class::Cell.new(name:, busy:)
  def shop(id, busy, rows: 1_000) = described_class::Shop.new(id:, busy:, rows:)
  def plan(own, others, shops) = described_class.plan(own, others, shops) { true }.map { [it.shop.id, it.to] }
  def best(...) = plan(...).first

  it "leaves a cell alone that is not too busy" do
    expect(best(cell("a", 0.7), [cell("b", 0.0)], [shop("x", 0.3)])).to be_nil
  end

  it "takes the shop that evens things out, to the quietest cell" do
    expect(best(cell("a", 0.9), [cell("b", 0.3), cell("c", 0.1)], [shop("x", 0.1), shop("y", 0.35)])).to eq(%w[y c])
  end

  it "prefers a shop with little to copy when the gain is much the same" do
    shops = [shop("old", 0.32, rows: 150_000), shop("new", 0.3, rows: 2_000)]
    expect(best(cell("a", 0.9), [cell("b", 0.1)], shops)).to eq(%w[new b])
  end

  it "sends the neighbours away from a shop that is too big for any other cell" do
    expect(best(cell("a", 0.95), [cell("b", 0.1)], [shop("giant", 0.8), shop("small", 0.06)])).to eq(%w[small b])
  end

  it "does nothing when every cell is busy" do
    expect(best(cell("a", 0.95), [cell("b", 0.5), cell("c", 0.54)], [shop("x", 0.3)])).to be_nil
  end

  it "sends as many as it takes to have room again, but no more than three" do
    small = Array.new(10) { shop(it, 0.06) }
    large = [shop("x", 0.3), shop("y", 0.29), shop("z", 0.17)]
    expect(plan(cell("a", 0.9), [cell("b", 0.2), cell("c", 0.2)], large).size).to eq(2)
    expect(plan(cell("a", 0.9), [cell("b", 0.2), cell("c", 0.2)], small).size).to eq(3)
  end

  it "counts what it is sending already" do
    expect(plan(cell("a", 0.95), [cell("b", 0.3)], [shop("x", 0.2), shop("y", 0.2)])).to eq([%w[x b]])
  end

  it "takes the next best when a move is refused" do
    shops = [shop("x", 0.3), shop("y", 0.2)]
    moves = described_class.plan(cell("a", 0.8), [cell("b", 0.1)], shops) { it.shop.id != "x" }
    expect(moves.map { it.shop.id }).to eq(%w[y])
  end

  # Thousands of made-up days: shops of very different sizes, where the load jumps about.
  it "never overfills a cell, never sends a shop in circles, and settles" do
    300.times do |seed|
      random = Random.new(seed)
      shops = Array.new(40) { |i| [i, 0.25 * (random.rand**6)] }.to_h
      home = shops.transform_values { random.rand < 0.6 ? 0 : random.rand(1..2) }
      place = home.dup
      total = ->(i) { 0.1 + shops.sum { |id, busy| place[id] == i ? busy : 0 } }
      moved = Hash.new(0)
      20.times { shops[random.rand(40)] *= random.rand(1.0..3.0) }
      quiet = 0
      60.times do
        before = moved.values.sum
        3.times do |i|
          mine = shops.filter_map { |id, busy| shop(id, busy) if place[id] == i && home[id] == i }
          others = ([0, 1, 2] - [i]).map { cell(it, total.call(it)) }
          described_class.plan(cell(i, total.call(i)), others, mine) { true }.each do |move|
            place[move.shop.id] = move.to
            moved[move.shop.id] += 1
            expect(total.call(move.to)).to be <= described_class::ROOM + 1e-9
          end
        end
        quiet = moved.values.sum == before ? quiet + 1 : 0
      end
      expect(quiet).to be > 10
      expect(moved.values.max.to_i).to be <= 1
    end
  end
end
