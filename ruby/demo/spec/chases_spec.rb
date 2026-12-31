# frozen_string_literal: true

RSpec.describe Jwallet::Demo::Chases do
  let(:release) { Queue.new }
  let(:make) do
    lambda do |**|
      instance_double(Jwallet::Demo::Chase, id: SecureRandom.hex(4)).tap { |chase| allow(chase).to receive(:run) { release.pop } }
    end
  end
  let(:chases) { described_class.new(db: nil, shared: true, make:) }

  def start(visitor = "a") = chases.start(visitor:)

  def let_them_finish(count = 1)
    count.times { release << true }
    chases.instance_variable_get(:@threads).each { it.join(2) }
  end

  it "runs three at a time and hands each back by its id" do
    begun = %w[a b c].map { start(it) }
    expect(chases.look(begun[1].id)).to be(begun[1])
    expect(chases.look("somebody")).to be_nil
    expect(start("d")).to eq(["everybody", 5])
    let_them_finish(3)
    expect(start("d")).to respond_to(:run)
    let_them_finish
  end

  it "gives a visitor four, then asks them to wait, and the next visitor their own" do
    4.times { start.then { let_them_finish } }
    expect(start).to match(["visitor", be_between(1, 45)])
    expect(start("b")).to respond_to(:run)
    let_them_finish
  end

  it "takes no more once it was told to stop" do
    chases.stop
    expect(start).to eq(["everybody", 5])
  end
end
