# frozen_string_literal: true

require "rails_helper"
require "grpc/health/checker"

# Kubernetes keeps the old copy until the new one says it has reached core (deploy/k8s/base/apps/edge-api).
RSpec.describe "readiness" do # rubocop:disable RSpec/DescribeClass
  let(:checker) { Grpc::Health::Checker.new }
  let(:server) { GRPC::RpcServer.new(pool_size: 1) }
  let(:port) { server.add_http2_port("127.0.0.1:0", :this_port_is_insecure) }

  before do
    allow(CoreClient).to receive(:address).and_return("127.0.0.1:#{port}")
    server.handle(checker)
  end

  def ready = Jwallet::Telemetry::Health.ready["core"]

  it "is ready while core answers, and not before" do
    checker.set_status_for_services(Grpc::Health::V1::HealthCheckResponse::ServingStatus::NOT_SERVING, "")
    thread = Thread.new { server.run }
    server.wait_till_running
    expect(ready).to eq("failing")
    checker.set_status_for_services(Grpc::Health::V1::HealthCheckResponse::ServingStatus::SERVING, "")
    expect(ready).to eq("ok")
  ensure
    server.stop
    thread&.join
  end
end
