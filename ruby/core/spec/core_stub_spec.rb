# frozen_string_literal: true

require "jwallet/core/server"
require "jwallet/core_stub"

RSpec.describe Jwallet::CoreStub do
  # A core that answers every balance with NotFound, and says when it was asked.
  def copy(port, seen)
    service = Class.new(Jwallet::Core::V1::WalletService::Service) do
      define_method(:get_balance) { |_request, _call| (seen << port) && raise(GRPC::NotFound, "reached") }
    end
    # A thread is free again a moment after its answer went out, so one would refuse the next call now and then.
    GRPC::RpcServer.new(pool_size: 4, poll_period: 1).tap do |server|
      server.add_http2_port("127.0.0.1:#{port}", :this_port_is_insecure)
      server.handle(service.new)
    end
  end

  def repeated(service) = described_class.repeatable(service)

  it "sends a call again only when that cannot do anything twice" do
    expect(repeated(Jwallet::Core::V1::WalletService::Service)).to include("Transfer", "GetBalance")
    services = Jwallet::Core::V1.constants.map { Jwallet::Core::V1.const_get(it) }.grep(Module)
    services.select { it.const_defined?(:Service, false) }.map { it::Service }.each do |service|
      (service.rpc_descs.keys.map(&:to_s) - repeated(service)).each { expect(it).not_to match(/\A(Get|List)/) }
      repeated(service).grep_v(described_class::HARMLESS).each do |name|
        expect(service.rpc_descs[name.to_sym].input.descriptor.lookup("idempotency")).not_to be_nil
      end
    end
  end

  it "carries a call across a core that is not there yet" do
    port = TCPServer.open("127.0.0.1", 0) { it.addr[1] }
    server = GRPC::RpcServer.new(pool_size: 1, poll_period: 1)
    service = Class.new(Jwallet::Core::V1::WalletService::Service) do
      def get_balance(_request, _call) = raise(GRPC::NotFound, "reached")
    end
    late = Thread.new do
      sleep 0.4
      server.add_http2_port("127.0.0.1:#{port}", :this_port_is_insecure)
      server.handle(service.new)
      server.run
    end
    stub = described_class.build(Jwallet::Core::V1::WalletService, "127.0.0.1:#{port}", caller: "spec")
    expect { stub.get_balance(Jwallet::Core::V1::GetBalanceRequest.new, deadline: Time.now + 8) }.to raise_error(GRPC::NotFound)
  ensure
    server.stop
    late.join
  end

  it "shares calls between the copies of core, and does without one that is gone" do
    ports = Array.new(2) { TCPServer.open("127.0.0.1", 0) { it.addr[1] } }
    seen = []
    servers = ports.map { |port| copy(port, seen) }
    running = servers.map { |server| Thread.new { server.run } }
    servers.each(&:wait_till_running)
    stub = described_class.build(Jwallet::Core::V1::WalletService, ports.map { "127.0.0.1:#{it}" }.join(","), caller: "spec")
    ask = lambda do
      expect { stub.get_balance(Jwallet::Core::V1::GetBalanceRequest.new, deadline: Time.now + 8) }.to raise_error(GRPC::NotFound)
    end
    20.times { ask.call }
    expect(seen.uniq).to match_array(ports)

    servers.first.stop
    seen.clear
    20.times { ask.call }
    expect(seen.uniq).to eq([ports.last])
  ensure
    servers.last.stop
    running.each(&:join)
  end
end
