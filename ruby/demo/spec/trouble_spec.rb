# frozen_string_literal: true

require_relative "spec_helper"

RSpec.describe Jwallet::Demo::Trouble do
  let(:actions) { instance_double(Jwallet::Demo::Actions, db: nil) }
  let(:log) { [] }

  before do
    allow(Jwallet::Shared::Db).to receive(:transaction) { |*, &work| work.call }
    allow(actions).to receive(:order).and_return("order")
    allow(actions).to receive(:pay_as_guest).and_raise(Risk::Refused.new("payment_blocked"))
    allow(actions).to receive(:world).and_raise("nobody is here")
  end

  def play = described_class.new(actions, Time.now, desk: -> {}, log: log.method(:push)).play

  it "goes on with the next scene when one goes wrong, and leaves the mode as it was" do
    play
    expect(log.grep(/nobody is here/).size).to eq(2)
    expect(actions).to have_received(:pay_as_guest).exactly(11).times
    expect(Risk.mode).not_to eq("off")
  end
end
