# frozen_string_literal: true

require "jwallet/orchestrator/reports"

RSpec.describe Jwallet::Orchestrator::Reports do
  it "has core add up finished days" do
    stub = instance_double(Jwallet::Core::V1::ReportsService::Stub,
                           build_reports: Jwallet::Core::V1::BuildReportsResponse.new(shops: 7))
    expect(described_class::Build.new(stub:).execute).to eq("shops" => 7)
  end

  it "asks again for as long as core had more to do than it had time for" do
    stub = instance_double(Jwallet::Core::V1::ReportsService::Stub,
                           build_reports: Jwallet::Core::V1::BuildReportsResponse.new(shops: 7))
    build = described_class::Build.new(stub:)
    allow(build).to receive(:clock).and_return(0, 0, 20, 20, 20, 22)
    expect(Temporalio::Testing::ActivityEnvironment.new.run(build, nil)).to eq("shops" => 14)
  end

  it "has core queue the emails that are due" do
    stub = instance_double(Jwallet::Core::V1::ReportsService::Stub,
                           send_report_emails: Jwallet::Core::V1::SendReportEmailsResponse.new(due: 3))
    expect(described_class::Send.new(stub:).execute).to eq("due" => 3)
  end
end
