# frozen_string_literal: true

require "jwallet/orchestrator/reports"

RSpec.describe Jwallet::Orchestrator::Reports do
  it "has core add up finished days" do
    stub = instance_double(Jwallet::Core::V1::ReportsService::Stub,
                           build_reports: Jwallet::Core::V1::BuildReportsResponse.new(shops: 7))
    expect(described_class::Build.new(stub:).execute).to eq("shops" => 7)
  end

  it "has core queue the emails that are due" do
    stub = instance_double(Jwallet::Core::V1::ReportsService::Stub,
                           send_report_emails: Jwallet::Core::V1::SendReportEmailsResponse.new(due: 3))
    expect(described_class::Send.new(stub:).execute).to eq("due" => 3)
  end
end
