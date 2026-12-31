# frozen_string_literal: true

require "jwallet/core"
require "jwallet/core_stub"
require "jwallet/core_cells"

# Three cells that are only lambdas. What real ones do: test/cells/README.md.
RSpec.describe Jwallet::CoreStub::Cells do
  let(:v1) { Jwallet::Core::V1 }
  let(:asked) { [] }
  let(:answers) { %w[a b c].to_h { |cell| [cell, ->(_request) { cell }] } }
  let(:clock) { { now: 0.0 } }
  let(:gates) { answers.keys.to_h { [it, described_class::Gate.new(it, at_once: 2, clock: -> { clock[:now] })] } }
  let(:orders) { described_class.new(v1::OrdersService::Service, answers.keys.to_h { [it, fake(it)] }, gates:) }

  # Answers every method, and notes who was asked.
  def fake(cell)
    Object.new.tap do |stub|
      stub.define_singleton_method(:respond_to_missing?) { |*| true }
      log = asked
      reply = answers
      stub.define_singleton_method(:method_missing) { |_name, request, **| (log << cell) && reply[cell].call(request) }
    end
  end

  def id(cell) = Jwallet::Shared::Ids.made_in(Jwallet::Shared::Ids.mark(cell)) { Jwallet::Shared::Ids.lasting }
  def wrong(cell) = raise(GRPC::FailedPrecondition.new("wrong", { "error-code" => "wrong_cell", "cell" => cell }))
  def list(shop) = orders.list_orders(v1::ListOrdersRequest.new(merchant_id: shop))
  def pay(wallet, order) = orders.pay_with_wallet(v1::PayWithWalletRequest.new(wallet_id: wallet, order_id: order))
  def failing(times) = times.times { list(id("b")) rescue GRPC::Unavailable } # rubocop:disable Style/RescueModifier

  it "asks the cell an id was made in, and the first when it does not say" do
    expect([list(id("b")), list(id("c")), list(SecureRandom.uuid)]).to eq(%w[b c a])
  end

  it "pays in the cell of the wallet, wherever the shop is" do
    expect(pay(id("c"), id("b"))).to eq("c")
  end

  it "follows a shop that moved, and remembers where to" do
    shop = id("a")
    answers["a"] = ->(_) { wrong("c") }
    expect(Array.new(2) { list(shop) }).to eq(%w[c c])
    expect(asked).to eq(%w[a c c])

    answers.merge!("a" => ->(_) { "a" }, "c" => ->(_) { wrong("a") })
    expect(Array.new(2) { list(shop) }).to eq(%w[a a])
    expect(asked.last(3)).to eq(%w[c a a])
  end

  it "does not run in circles after two cells that send it to each other" do
    answers.merge!("a" => ->(_) { wrong("b") }, "b" => ->(_) { wrong("a") })
    expect { list(id("a")) }.to raise_error(GRPC::FailedPrecondition)
    expect(asked.size).to eq(4)
  end

  it "finds a shop that moved away from a cell that is down" do
    answers.merge!("a" => ->(_) { raise GRPC::Unavailable }, "b" => ->(_) { wrong("c") })
    shop = id("a")
    expect(list(shop)).to eq("c")
    asked.clear
    expect(list(shop)).to eq("c")
    expect(asked).to eq(%w[c])
  end

  it "looks nowhere else for a wallet" do
    answers["a"] = ->(_) { raise GRPC::Unavailable }
    expect { pay(id("a"), id("b")) }.to raise_error(GRPC::Unavailable)
    expect(asked).to eq(%w[a])
  end

  it "stops asking a cell that does not answer, but for one call a second" do
    %w[a c].each { |cell| answers[cell] = ->(_) { raise GRPC::NotFound } }
    answers["b"] = ->(_) { raise GRPC::DeadlineExceeded }
    failing(5)
    expect(asked.count("b")).to eq(5)
    10.times { expect { list(id("b")) }.to raise_error(GRPC::Unavailable, /not answering/) }
    expect(asked.count("b")).to eq(5)

    answers["b"] = ->(_) { "b" }
    clock[:now] += 1.1
    expect(Array.new(2) { list(id("b")) }).to eq(%w[b b])
  end

  it "takes a refusal for a sign of life" do
    answers["b"] = ->(_) { raise GRPC::Unavailable.new("busy", { "error-code" => "try_again" }) }
    20.times { expect { list(id("b")) }.to raise_error(GRPC::Unavailable, /busy/) }
    expect(asked.uniq).to eq(%w[b])
  end

  it "keeps a full cell's customers away from the others" do
    held = Queue.new
    answers["b"] = ->(_) { held.pop }
    waiting = Array.new(2) { Thread.new { list(id("b")) } }
    sleep(0.01) until asked.size == 2
    expect { list(id("b")) }.to raise_error(GRPC::Unavailable, /too many/)
    expect(asked).to eq(%w[b b])
    expect(list(id("a"))).to eq("a")
  ensure
    2.times { held << "b" }
    expect(waiting.map(&:value)).to eq(%w[b b])
  end
end
