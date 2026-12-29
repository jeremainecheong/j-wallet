# frozen_string_literal: true

require "jwallet/core/server"

RSpec.describe Jwallet::Core::CallerPermissions do
  let(:served) do
    Jwallet::Core::Server::SERVICES.to_h do |service|
      methods = service.rpc_descs.keys.map { |name| GRPC::GenericService.underscore(name.to_s) }
      [service.service_name.delete_prefix("jwallet.core.v1."), methods]
    end
  end

  it "says who may call every method core serves, and names no others" do
    listed = described_class::BY_METHOD.transform_values { |methods| methods.keys.sort }
    expect(listed).to eq(served.transform_values(&:sort)),
                      "add the new method to lib/jwallet/core/caller_permissions.rb and decide who may call it"
  end

  it "names only known callers" do
    named = described_class::BY_METHOD.values.flat_map(&:values).flatten.uniq
    expect(named - described_class::CALLERS).to be_empty
  end

  it "keeps Stripe's side of a payment to the orchestrator" do
    service = "jwallet.core.v1.CardPaymentsService"
    expect(described_class.allowed?("orchestrator", service, :apply_payment_intent)).to be(true)
    expect(described_class.allowed?("edge_api", service, :apply_payment_intent)).to be(false)
    expect(described_class.allowed?("edge_api", service, :made_up)).to be(false)
  end
end
