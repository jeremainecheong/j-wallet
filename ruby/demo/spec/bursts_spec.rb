# frozen_string_literal: true

RSpec.describe Jwallet::Demo::Bursts do
  let(:db) { instance_double(Sequel::Database, disconnect: nil) }
  let(:people) { instance_double(Jwallet::Demo::Burst::People, settle_up: nil) }
  let(:release) { Queue.new }
  let(:bursts) { described_class.new(db:, onlooker: db, bystander: "w", shared: true, log: ->(_) {}) }

  before do
    allow(Jwallet::Demo::Burst::People).to receive(:open).and_return(people)
    allow(Jwallet::Demo::Burst).to receive(:new) do |**asked|
      done = { id: SecureRandom.hex(3), paid: asked[:size], right?: true, progress: asked }
      instance_double(Jwallet::Demo::Burst, **done).tap do |burst|
        allow(burst).to receive(:run) { release.pop }
      end
    end
  end

  def fire(visitor = "a") = bursts.fire(size: 100, trouble: "none", visitor:)

  def let_it_finish
    release << true
    Timeout.timeout(2) { sleep 0.005 until bursts.look[:ready] }
  end

  it "fires one by itself, then lets one run at a time" do
    expect(fire).to have_attributes(why: "busy")
    bursts.open
    let_it_finish
    running = fire
    expect(fire("b")).to have_attributes(why: "busy", id: running.id)
    let_it_finish
    expect(bursts.look[:so_far]).to eq(bursts: 2, payments: 350, right: 2)
  end

  it "keeps the button for everybody" do
    bursts.open
    let_it_finish
    4.times do
      expect(fire).not_to be_a(described_class::Refused)
      let_it_finish
    end
    expect(fire).to have_attributes(why: "visitor", wait: be_between(50, 60))
    expect(fire("b")).not_to be_a(described_class::Refused)
    let_it_finish
  end

  it "takes no more once it was told to stop" do
    bursts.open
    let_it_finish
    bursts.stop
    expect(fire).to have_attributes(why: "busy")
  end
end
