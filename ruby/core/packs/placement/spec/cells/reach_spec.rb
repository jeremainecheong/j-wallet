# frozen_string_literal: true

require_relative "cells"
require "socket"

# A wire to a database that can be made to go silent, or be cut.
class Wire
  attr_reader :port

  def initialize(host, port)
    @server = TCPServer.new("127.0.0.1", 0)
    @port = @server.addr[1]
    @open = []
    @thread = Thread.new do
      loop do
        near = @server.accept
        next near.close if @cut

        far = TCPSocket.new(host, port)
        @open.push(near, far)
        [[near, far], [far, near]].each { |from, to| Thread.new { carry(from, to) } }
      end
    end
  end

  def silent! = @silent = true

  def cut!
    @cut = true
    @open.each { it.close rescue nil } # rubocop:disable Style/RescueModifier
  end

  def mend! = @silent = @cut = false

  def close
    @thread.kill
    @server.close
  end

  private

  def carry(from, to)
    loop do
      data = from.readpartial(16_384)
      sleep 0.02 while @silent
      to.write(data)
    end
  rescue IOError, SystemCallError
    [from, to].each { it.close rescue nil } # rubocop:disable Style/RescueModifier
  end
end

RSpec.describe Placement::Reach, :cells, :db do
  let(:uri) { URI(CellHelpers.urls.fetch("c")) }
  let(:wire) { Wire.new(uri.host, uri.port) }
  let(:url) { URI::Generic.build(scheme: uri.scheme, userinfo: uri.userinfo, host: "127.0.0.1", port: wire.port, path: uri.path, query: uri.query).to_s }
  let(:away) do
    described_class.guard(Jwallet::Shared::Db.connect(url, max_connections: 4, pool_timeout: 0.3, test: false), "c")
  end

  before { stub_const("Placement::Reach::LIMIT", 0.6) }

  after do
    away.disconnect
    wire.close
  end

  def seconds
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    yield
    Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
  end

  def ask = away.get(1)

  it "ends the wait for a database that is silent, then nobody waits, then all is well again" do
    expect(ask).to eq(1)
    wire.silent!
    first = seconds { described_class::FAILURES.times { expect { ask }.to raise_error(described_class::Unreachable) } }
    expect(first).to be < 7 # a new connection may take 3 seconds to give up
    expect(seconds { 200.times { expect { ask }.to raise_error(described_class::Unreachable) } }).to be < 0.1

    wire.mend!
    sleep 0.1 until away.reach.open?
    expect(ask).to eq(1)
  end

  it "cuts a transaction short and leaves nothing of it" do
    id = SecureRandom.uuid
    expect do
      Jwallet::Shared::Db.transaction(away) do |db|
        db[Placement::Visitors::TABLE].insert(wallet_id: id, cluster: "x")
        wire.silent!
        db.get(1)
      end
    end.to raise_error(described_class::Unreachable)
    wire.mend!
    expect(CellHelpers.dbs["c"][Placement::Visitors::TABLE].where(wallet_id: id).count).to eq(0)
  end

  it "keeps nothing locked there when this side freezes in the middle" do
    stub_const("Placement::Reach::LIMIT", 60) # a frozen process cuts nothing
    shop = shop_in("b")
    locked = Queue.new
    there = Placement::Clusters.others.find { it.name == "b" }.db
    frozen = Thread.new do
      there.transaction do
        there[Merchants::TABLE].where(id: shop).for_update.first
        locked << true
        sleep(2.5)
      end
    end
    frozen.report_on_exception = false
    locked.pop
    expect(seconds { CellHelpers.dbs["b"][Merchants::TABLE].where(id: shop).update(lives_here: true) }).to be < 2
    expect { frozen.value }.to raise_error(described_class::Unreachable)
  end

  it "turns a request away at once when enough others are busy with that cell" do
    free = Queue.new
    waiting = Array.new(described_class::SEATS) do
      seated = Queue.new
      thread = Thread.new do
        described_class.request do
          2.times { away.reach.through { nil } } # one seat, however often it asks
          seated << true
          free.pop
        end
      end
      seated.pop
      thread
    end
    expect { described_class.request { away.reach.through { nil } } }.to raise_error(described_class::Unreachable, /too many/)
    expect(away.reach.through { :mover }).to eq(:mover)
    expect(away.reach).to be_open
    free.close
    waiting.each(&:join)
    expect(described_class.request { away.reach.through { :seated } }).to eq(:seated)
  end

  it "does not take a refusal for silence" do
    10.times { expect { away.get(Sequel.lit("1/0")) }.to raise_error(Sequel::DatabaseError) }
    expect(away.reach).to be_open
    expect(ask).to eq(1)
  end

  it "keeps payments going that need nothing from the silent cell" do
    shop = shop_in("b")
    lost = shop_in("c")
    wallet = wallet_in("a", 5_000)
    there = order("c", lost, 500)
    id = order("b", shop, 700)
    second = Placement::Clusters.others.find { it.name == "b" }
    Placement::Clusters.others = [second, Placement::Clusters::Cluster.new(name: "c", db: away, url:)]
    wire.silent!
    pay = ->(id, key) { Placement.pay_with_wallet(db, actor: "buyer", key:, order_id: id, wallet_id: wallet) }
    described_class::FAILURES.times { |i| expect { pay.call(there, "n#{i}-#{wallet}") }.to raise_error(Placement::Unreachable) }
    expect(balance_of(wallet)).to eq(5_000)
    expect(seconds { expect { pay.call(there, "again-#{wallet}") }.to raise_error(Placement::Unreachable) }).to be < 0.2
    expect(seconds { pay.call(id, "fine-#{wallet}") }).to be < 1
    expect(balance_of(wallet)).to eq(4_300)
  end

  it "keeps the money on its way while nobody knows, and settles it afterwards" do
    lost = shop_in("c")
    wallet = wallet_in("a", 5_000)
    id = order("c", lost, 500)
    others = Placement::Clusters.others
    Placement::Clusters.others = [others.first, Placement::Clusters::Cluster.new(name: "c", db: away, url:)]
    # The cell goes silent just when the money has left.
    allow(Idempotency).to receive(:settle).and_wrap_original do |settle, *args, **options, &block|
      wire.silent! if options[:operation] == "placement.pay"
      settle.call(*args, **options, &block)
    end
    expect { Placement.pay_with_wallet(db, actor: "buyer", key: "m-#{wallet}", order_id: id, wallet_id: wallet) }
      .to raise_error(Placement::Unreachable)
    expect(balance_of(wallet)).to eq(4_500)
    expect(Placement.sweep(db, older_than: -1)).to be_a(Integer)

    RSpec::Mocks.space.proxy_for(Idempotency).reset
    wire.mend!
    sleep 0.1 until away.reach.open?
    paid = Placement.pay_with_wallet(db, actor: "buyer", key: "m-#{wallet}", order_id: id, wallet_id: wallet)
    expect(paid).to include("order_id" => id)
    expect(balance_of(wallet)).to eq(4_500)
    Placement::Clusters.others = nil
  end
end
