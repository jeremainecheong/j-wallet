# frozen_string_literal: true

require "jwallet/core/server"

# Real calls over a real port, so this also proves the interceptor is wired in.
RSpec.describe Jwallet::Core::CallerAuth do
  let(:tokens) { { "edge_api" => %w[edge-token-new-0001 edge-token-old-0001], "orchestrator" => ["orchestrator-token-1"] } }
  let(:payments) do
    Class.new(Jwallet::Core::V1::CardPaymentsService::Service) do
      def start_card_payment(_request, _call) = Jwallet::Core::V1::StartCardPaymentResponse.new
      def get_card_payment(_request, _call) = Jwallet::Core::V1::GetCardPaymentResponse.new
      def apply_payment_intent(_request, _call) = Jwallet::Core::V1::ApplyPaymentIntentResponse.new
    end
  end

  let(:server) do
    GRPC::RpcServer.new(pool_size: 2, interceptors: [described_class.new(tokens)]).tap do |server|
      server.handle(payments.new)
      server.handle(Grpc::Health::Checker.new.tap { it.add_status("", :SERVING) })
    end
  end
  let!(:address) { "127.0.0.1:#{server.add_http2_port('127.0.0.1:0', :this_port_is_insecure)}" }

  let(:running) { Thread.new { server.run } }

  before do
    running
    server.wait_till_running
  end

  after do
    server.stop
    running.join
  end

  def stub(service, token)
    service::Stub.new(address, :this_channel_is_insecure, interceptors: token ? [Jwallet::CoreStub::CallerToken.new(token)] : [])
  end

  def read(token)
    stub(Jwallet::Core::V1::CardPaymentsService, token).get_card_payment(Jwallet::Core::V1::GetCardPaymentRequest.new)
  end

  def apply(token)
    stub(Jwallet::Core::V1::CardPaymentsService, token).apply_payment_intent(Jwallet::Core::V1::ApplyPaymentIntentRequest.new)
  end

  def start(token)
    stub(Jwallet::Core::V1::CardPaymentsService, token).start_card_payment(Jwallet::Core::V1::StartCardPaymentRequest.new)
  end

  it "refuses a call with no token or a wrong one" do
    [nil, "", "edge-token-new-000", "orchestrator"].each do |token|
      expect { read(token) }.to raise_error(GRPC::PermissionDenied) { |e| expect(e.metadata["error-code"]).to eq("caller_refused") }
    end
  end

  it "lets a caller use its own methods only, with either token while one is replaced" do
    tokens["edge_api"].each { |token| expect(read(token)).to be_a(Jwallet::Core::V1::GetCardPaymentResponse) }
    expect { apply("edge-token-new-0001") }.to raise_error(GRPC::PermissionDenied)
    expect(apply("orchestrator-token-1")).to be_a(Jwallet::Core::V1::ApplyPaymentIntentResponse)
    expect { start("orchestrator-token-1") }.to raise_error(GRPC::PermissionDenied)
  end

  it "answers health checks without a token" do
    response = stub(Grpc::Health::V1::Health, nil).check(Grpc::Health::V1::HealthCheckRequest.new)
    expect(response.status).to eq(:SERVING)
  end

  it "refuses to start without tokens, or with short ones" do
    expect { described_class.from_env({}) }.to raise_error(described_class::NotConfigured, /CORE_TOKEN_EDGE_API/)
    expect { described_class.from_env("CORE_TOKEN_EDGE_API" => "short") }.to raise_error(described_class::NotConfigured, /16/)
  end
end
