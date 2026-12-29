# frozen_string_literal: true

RSpec.describe Jwallet::CoreStub do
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
end
