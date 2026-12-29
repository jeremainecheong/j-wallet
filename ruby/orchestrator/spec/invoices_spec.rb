# frozen_string_literal: true

require "temporalio/testing"
require "jwallet/orchestrator/invoices"

RSpec.describe Jwallet::Orchestrator::Invoices::SendReminders do
  it "asks core until a page is not full" do
    stub = instance_double(Jwallet::Core::V1::InvoicesService::Stub)
    pages = [200, 200, 3].map { Jwallet::Core::V1::RunInvoiceRemindersResponse.new(count: it) }
    allow(stub).to receive(:run_invoice_reminders).and_return(*pages)
    result = Temporalio::Testing::ActivityEnvironment.new.run(described_class.new(stub:))
    expect(result).to eq("looked_at" => 403)
  end
end
