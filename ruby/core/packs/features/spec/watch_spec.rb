# frozen_string_literal: true

RSpec.describe Features::Watch do
  let(:stops) { [] }
  let(:clock) { [1_000] }
  let(:shops) { Array.new(4) { SecureRandom.uuid } }

  before do
    described_class.forget
    described_class.clock = -> { clock.first }
    allow(Features::Live).to receive_messages(db: :none)
    allow(Features::Desk).to receive(:stop_by_itself) { |_, key, shop, **| stops << [key, shop] }
  end

  after do
    described_class.clock = nil
    described_class.forget
  end

  def ask(shop = shops.first, fails: false, key: "deals")
    described_class.request(failure: ->(error) { error.is_a?(NoMethodError) }) do
      described_class.note(key, shop) if key
      raise fails if fails
    end
  rescue StandardError
    nil
  end

  def break_it(shop = shops.first, **) = ask(shop, fails: NoMethodError, **)

  it "turns it off at the one shop where it keeps failing, and not before" do
    4.times { break_it }
    expect(stops).to be_empty
    break_it
    expect(stops).to eq([["deals", shops.first]])
  end

  it "turns it off for everybody once it fails at several shops" do
    shops.first(3).each { |shop| 2.times { break_it(shop) } }
    expect(stops).to eq([["deals", nil]])
  end

  it "takes no refusal for a failure" do
    20.times { ask(fails: ArgumentError) }
    expect(stops).to be_empty
  end

  it "leaves a feature on that mostly works" do
    40.times { ask }
    7.times { break_it }
    expect(stops).to be_empty
  end

  it "leaves it on when everything else fails as well" do
    10.times { break_it(nil, key: nil) }
    10.times { break_it }
    expect(stops).to be_empty
  end

  it "forgets what is more than a minute old, and what came before it was turned on" do
    4.times { break_it }
    clock[0] += 70
    4.times { break_it }
    described_class.forget(["deals"])
    4.times { break_it }
    expect(stops).to be_empty
  end

  it "holds against one way of doing something only what happened in it" do
    described_class.request(failure: ->(_) { true }) do
      expect(Features.trying("shared_payments") { :answer }).to eq(:answer)
      raise "in what came after"
    end
  rescue RuntimeError
    expect(described_class.send(:recent, "shared_payments")).to eq(nil => [1, 0])
  end

  it "turns off a way of doing something that cannot say for which shop" do
    5.times do
      described_class.request(failure: ->(_) { true }) { Features.trying("shared_payments") { raise "broken" } }
    rescue RuntimeError
      nil
    end
    expect(stops).to eq([["shared_payments", nil]])
  end

  it "never hides the request's own error behind trouble of its own" do
    allow(Features::Desk).to receive(:stop_by_itself).and_raise(Sequel::DatabaseError)
    expect do
      5.times do |i|
        described_class.request(failure: ->(_) { true }) do
          described_class.note("deals", shops.first)
          raise "broken #{i}"
        end
      rescue RuntimeError
        raise if i == 4
      end
    end.to raise_error("broken 4")
  end
end
