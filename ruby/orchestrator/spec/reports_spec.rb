# frozen_string_literal: true

require "jwallet/orchestrator/reports"

RSpec.describe Jwallet::Orchestrator::Reports do
  it "has core add up finished days" do
    stub = instance_double(Jwallet::Core::V1::ReportsService::Stub,
                           build_reports: Jwallet::Core::V1::BuildReportsResponse.new(shops: 7))
    expect(described_class::Build.new(stub:).execute).to eq("shops" => 7)
  end
end
