# frozen_string_literal: true

require "socket"
require "jwallet/telemetry/temporal"

RSpec.describe Jwallet::Telemetry::Temporal do
  def start_with(address)
    stub_const("ENV", ENV.to_h.merge("TEMPORAL_ADDRESS" => address))
    described_class.connect_for_requests(seconds: 1).start_workflow("Any", {}, id: "any", task_queue: "any")
  end

  it "starts without Temporal, and says within seconds that a workflow could not be started" do
    free = TCPServer.new("127.0.0.1", 0).then { |server| server.addr[1].tap { server.close } }
    began = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    expect { start_with("127.0.0.1:#{free}") }.to raise_error(Temporalio::Error::RPCError)
    expect(Process.clock_gettime(Process::CLOCK_MONOTONIC) - began).to be < 5
  end
end
