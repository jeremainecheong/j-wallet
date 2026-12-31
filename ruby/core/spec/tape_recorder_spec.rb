# frozen_string_literal: true

require "jwallet/core/server"
require "jwallet/shadow"

# Real calls over a real port, read by the reader that bin/shadow uses.
RSpec.describe Jwallet::Core::TapeRecorder do
  let(:tape) { Jwallet::Core::Tape.new }
  let(:tokens) { { "edge_api" => ["edge-token-0000001"], "shadow" => ["shadow-token-000001"] } }
  let(:orders) do
    Class.new(Jwallet::Core::V1::OrdersService::Service) do
      def create_order(request, _call)
        order = Jwallet::Core::V1::Order.new(merchant_reference: request.merchant_reference)
        Jwallet::Core::V1::CreateOrderResponse.new(order:)
      end

      def get_order(request, _call)
        raise "broken" if request.id == "broken"

        raise GRPC::NotFound.new("no order", { "error-code" => "resource_missing" })
      end
    end
  end
  let(:server) do
    interceptors = [Jwallet::Core::CallerAuth.new(tokens), described_class.new(tape)]
    GRPC::RpcServer.new(pool_size: 4, interceptors:).tap do |server|
      server.handle(orders.new)
      server.handle(Jwallet::Core::TapeService.new(tape))
    end
  end
  let!(:address) { "127.0.0.1:#{server.add_http2_port('127.0.0.1:0', :this_port_is_insecure)}" }
  let(:running) { Thread.new { server.run } }
  let(:edge) { stub(Jwallet::Core::V1::OrdersService, "edge-token-0000001") }

  before do
    running
    server.wait_till_running
  end

  after do
    server.stop
    running.join
  end

  def stub(service, token)
    service::Stub.new(address, :this_channel_is_insecure, interceptors: [Jwallet::CoreStub::CallerToken.new(token)])
  end

  def ask(reference) = edge.create_order(Jwallet::Core::V1::CreateOrderRequest.new(merchant_reference: reference))
  def look(id) = edge.get_order(Jwallet::Core::V1::GetOrderRequest.new(id:), metadata: { "x-risk-address" => "203.0.113.9" })

  it "writes down who asked what and what came back, answers and refusals alike, without anybody's token" do
    ask("before")
    reader = Jwallet::Shadow::Reader.new(address, stub: stub(Jwallet::Core::V1::TapeService, "shadow-token-000001")).start
    ask("during")
    expect { look("x") }.to raise_error(GRPC::NotFound)
    expect { look("broken") }.to raise_error(GRPC::Unknown)
    entries = []
    100.times { entries.concat(reader.take).size >= 3 ? break : sleep(0.02) }
    reader.stop

    expect(entries.map(&:rpc)).to eq(%w[CreateOrder GetOrder GetOrder])
    expect(entries.map(&:caller).uniq).to eq(["edge_api"])
    answer = Jwallet::Core::V1::CreateOrderResponse.decode(entries.first.response)
    expect(answer.order.merchant_reference).to eq("during")
    expect(entries[1].refusal).to have_attributes(code: 5, error_code: "resource_missing", message: "no order")
    expect(entries[1].risk_address).to eq("203.0.113.9")
    expect(entries[2].refusal).to have_attributes(code: 2, message: "RuntimeError")
    expect(entries.map(&:to_proto).join).not_to include("edge-token")
  end

  it "shows the tape to nobody but its own caller" do
    request = Jwallet::Core::V1::ReadTapeRequest.new
    expect { stub(Jwallet::Core::V1::TapeService, "edge-token-0000001").read_tape(request) }.to raise_error(GRPC::PermissionDenied)
    expect { stub(Jwallet::Core::V1::OrdersService, "shadow-token-000001").create_order(Jwallet::Core::V1::CreateOrderRequest.new) }
      .to raise_error(GRPC::PermissionDenied)
  end

  it "answers the caller when recording itself goes wrong" do
    tape.read(tape_id: "", after: 0)
    allow(tape).to receive(:add).and_raise("no room")
    expect(ask("fine").order.merchant_reference).to eq("fine")
  end

  it "asks again when core is too busy to say" do
    busy = 0
    allow(tape).to receive(:read).and_wrap_original do |read, **at|
      raise GRPC::ResourceExhausted, "No free threads" if at[:after].positive? && (busy += 1) < 4

      read.call(**at)
    end
    reader = Jwallet::Shadow::Reader.new(address, stub: stub(Jwallet::Core::V1::TapeService, "shadow-token-000001")).start
    3.times { ask("one") }
    sleep(1)
    ask("two")
    entries = []
    100.times { entries.concat(reader.take).size >= 4 ? break : sleep(0.02) }
    reader.stop
    expect(entries.size).to eq(4)
    expect(busy).to be >= 4
    expect(reader.torn).to be_nil
  end

  it "says that there is a gap when core left calls out or started again" do
    allow(tape).to(receive(:read).and_wrap_original do |read, **at|
      read.call(**at).with(lost: at[:after].zero? && at[:tape_id].empty? ? 0 : 3)
    end)
    reader = Jwallet::Shadow::Reader.new(address, stub: stub(Jwallet::Core::V1::TapeService, "shadow-token-000001")).start
    100.times { reader.torn ? break : sleep(0.02) }
    expect(reader.torn).to include("leave out 3 calls")
    reader.stop
  end
end
