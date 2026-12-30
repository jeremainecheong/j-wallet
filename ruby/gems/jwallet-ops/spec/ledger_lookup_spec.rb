# frozen_string_literal: true

RSpec.describe Jwallet::Ops::Queries::LedgerLookup, :db do
  subject(:lookup) { described_class.new(ops_db) }

  let(:cash) { ledger_account }
  let(:merchant) { ledger_account(owner_type: "merchant", purpose: "available") }
  let(:payment_id) { uuid }

  it "finds every journal for a reference id with postings, accounts and a balance check" do
    capture = journal(reference_type: "payment", reference_id: payment_id, entries: [[cash, 1_000], [merchant, -1_000]],
                      at: Time.now - 60)
    fee = journal(reference_type: "payment", reference_id: payment_id, entries: [[merchant, -30], [cash, 30]])
    journal(reference_type: "payment", reference_id: uuid, entries: [[cash, 1], [merchant, -1]])

    result = lookup.call(payment_id)
    expect(result.reference_id).to eq(payment_id)
    expect(result.journals.map { |j| j[:id] }).to eq([capture, fee])
    expect(result.journals).to all(include(balanced: true))
    postings = result.journals.first[:postings]
    expect(postings).to contain_exactly(include(account_id: cash, owner_type: "platform", amount: 1_000),
                                        include(account_id: merchant, owner_type: "merchant", purpose: "available",
                                                owner_name: nil, amount: -1_000))
  end

  it "finds a journal by its own id and includes journals that reverse it" do
    original = journal(reference_type: "refund", reference_id: uuid, entries: [[cash, 500], [merchant, -500]],
                       at: Time.now - 60)
    reversal = journal(reference_type: "refund_reversal", reference_id: uuid, entries: [[cash, -500], [merchant, 500]],
                       reverses: original)

    expect(lookup.call(original).journals.map { |j| j[:id] }).to eq([original, reversal])
  end

  it "narrows by reference type with type:id" do
    dispute_id = uuid
    journal(reference_type: "dispute", reference_id: dispute_id, entries: [[cash, 1], [merchant, -1]])
    expect(lookup.call("dispute:#{dispute_id}").journals.size).to eq(1)
    expect(lookup.call("payout:#{dispute_id}").journals).to be_empty
  end

  it "flags a journal whose postings do not sum to zero" do
    broken = journal(reference_type: "spec", reference_id: uuid, entries: [[cash, 100], [merchant, -99]])
    expect(lookup.call(broken).journals.first[:balanced]).to be(false)
  end

  it "returns no journals for text that is not a UUID" do
    ["", "pi_123", "payment:nope", "Robert'); DROP TABLE--:#{uuid}"].each do |query|
      expect(lookup.call(query).journals).to eq([])
    end
  end
end
