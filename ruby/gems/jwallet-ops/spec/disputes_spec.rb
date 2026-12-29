# frozen_string_literal: true

RSpec.describe Jwallet::Ops::Queries::Disputes, :db do
  subject(:disputes) { described_class.new(ops_db) }

  def ids(rows) = rows.map { |r| r[:id] }

  it "lists open disputes by evidence deadline, then closed ones newest first" do
    later = dispute(evidence_due_by: Time.now + (9 * 86_400))
    sooner = dispute(evidence_due_by: Time.now + 86_400, status: "UNDER_REVIEW")
    closed_old = dispute(status: "WON", disposition: "WON", opened_at: Time.now - (40 * 86_400), closed_at: Time.now - 86_400)
    closed_new = dispute(status: "LOST", disposition: "LOST", opened_at: Time.now - (5 * 86_400), closed_at: Time.now)

    mine = [later, sooner, closed_old, closed_new].map { |d| d[:id] }
    expect(ids(disputes.list(limit: 500)).select { |id| mine.include?(id) })
      .to eq([sooner[:id], later[:id], closed_new[:id], closed_old[:id]])
  end

  it "filters by status and merchant" do
    merchant = uuid
    open_one = dispute(merchant_id: merchant)
    won = dispute(status: "WON", disposition: "WON", closed_at: Time.now, merchant_id: merchant)

    expect(ids(disputes.list(statuses: described_class::OPEN_STATUSES, merchant_id: merchant))).to include(open_one[:id])
    expect(ids(disputes.list(statuses: described_class::OPEN_STATUSES, merchant_id: merchant))).not_to include(won[:id])
    expect(ids(disputes.list(merchant_id: merchant))).to contain_exactly(open_one[:id], won[:id])
  end

  it "finds one dispute with evidence, its timeline and its money movements" do
    d = dispute(merchant_id: uuid, evidence: Sequel.pg_jsonb({ "customer_communication" => "emails.pdf" }))
    admin[Sequel[:cases][:dispute_events]].insert(dispute_id: d[:id], kind: "opened", to_status: "NEEDS_RESPONSE",
                                                  actor: "stripe", created_at: Time.now - 60)
    admin[Sequel[:cases][:dispute_events]].insert(dispute_id: d[:id], kind: "evidence_submitted", from_status: "NEEDS_RESPONSE",
                                                  to_status: "UNDER_REVIEW", actor: "ops:jc")
    journal_id = journal(reference_type: "dispute", reference_id: d[:id],
                         entries: [[ledger_account, -5_000], [ledger_account, 5_000]])
    admin[Sequel[:cases][:dispute_movements]].insert(dispute_id: d[:id], kind: "WITHDRAWAL", amount: 5_000, currency: "USD",
                                                     journal_id:)

    expect(disputes.find(d[:id])).to include(id: d[:id], merchant_name: "Ops spec merchant",
                                             evidence: { "customer_communication" => "emails.pdf" })
    expect(disputes.events(d[:id]).map { |e| e[:kind] }).to eq(%w[opened evidence_submitted])
    expect(disputes.movements(d[:id])).to contain_exactly(include(kind: "WITHDRAWAL", amount: 5_000, journal_id:))
  end

  it "returns nil for an unknown or malformed id" do
    expect(disputes.find(uuid)).to be_nil
    expect(disputes.find("not-a-uuid")).to be_nil
  end
end
