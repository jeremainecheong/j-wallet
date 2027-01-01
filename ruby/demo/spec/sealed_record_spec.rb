# frozen_string_literal: true

RSpec.describe Jwallet::Demo::SealedRecord do
  let(:admin) { Sequel.mock(host: "postgres") }
  let(:db) { instance_double(Sequel::Database) }
  let(:record) { described_class.new(db:, admin:) }

  it "empties the record and says why there is a new one, and keeps the names of the old ones" do
    allow(LedgerLog).to receive_messages(keeps_log?: true, start_over: { id: 100 })
    record.start_over

    expect(LedgerLog).to have_received(:start_over).with(db, reason: described_class::REASON)
    emptied, forgotten = admin.sqls
    expect(emptied).to match(/\ATRUNCATE ledger_log\.entries(, ledger_log\.(?!logs)\w+)+\z/)
    expect(forgotten).to match(/DELETE FROM "ledger_log"."logs" WHERE \("id" < 40\)/)
    expect(Jwallet::Demo::Wipe::KEPT).to include("ledger_log.logs")
  end

  it "leaves everything alone where no record is kept" do
    allow(LedgerLog).to receive(:keeps_log?).and_return(false)
    record.start_over
    expect(admin.sqls).to be_empty
  end
end
