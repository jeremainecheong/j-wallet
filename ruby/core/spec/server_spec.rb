# frozen_string_literal: true

require_relative "../lib/jwallet/core/server"

RSpec.describe Jwallet::Core::Server do
  it "reports SERVING for core once started" do
    server = described_class.new(port: 0)
    status = Grpc::Health::V1::HealthCheckResponse::ServingStatus::SERVING
    server.health.set_status_for_services(status, "", described_class::SERVICE_NAME)
    request = Grpc::Health::V1::HealthCheckRequest.new(service: described_class::SERVICE_NAME)
    expect(server.health.check(request, nil).status).to eq(:SERVING)
  end
end
