# frozen_string_literal: true

require "jwallet/core/payouts_service"

RSpec.describe Jwallet::Core::PayoutsService, :db do
  def v1 = Jwallet::Core::V1
  def idem = v1::IdempotencyContext.new(actor: "spec", key: SecureRandom.uuid)

  subject(:service) { described_class.new(db:) }

  let(:merchant) { new_merchant }

  around do |example|
    previous = Payouts.destination_lookup
    Payouts.destination_lookup = ->(_db, _id) { { stripe_account_id: "acct_grpc", eligible: true, reasons: [] } }
    example.run
  ensure
    Payouts.destination_lookup = previous
  end

  before do
    merchant_id = merchant
    Jwallet::Shared::Db.transaction(db) do
      Ledger.post(db, kind: "spec_release", reference_type: "spec", reference_id: SecureRandom.uuid, currency: "USD",
                      entries: [[Ledger.platform_account(db, "test_funding", "USD"), -1_200],
                                [Payouts::Accounts.available(db, merchant_id, "USD"), 1_200]])
    end
  end

  def create = service.create_payout(v1::CreatePayoutRequest.new(idempotency: idem, merchant_id: merchant, currency: "USD"), nil)

  it "lists the merchant as due, creates, settles and explains a payout" do
    due = service.list_due_payouts(v1::ListDuePayoutsRequest.new(currency: "USD", minimum_minor: 1_000), nil)
    expect(due.merchant_ids).to include(merchant)

    payout = create.payout
    expect(payout.status).to eq(:PAYOUT_STATUS_PENDING)
    expect(payout.amount.amount_minor).to eq(1_200)

    tr = "tr_#{SecureRandom.hex(8)}"
    po = "po_#{SecureRandom.hex(8)}"
    service.record_payout_transfer(v1::RecordPayoutTransferRequest.new(payout_id: payout.id, stripe_transfer_id: tr), nil)
    service.record_payout_sent(v1::RecordPayoutSentRequest.new(payout_id: payout.id, stripe_payout_id: po), nil)
    paid = service.mark_payout_paid(v1::MarkPayoutPaidRequest.new(payout_id: payout.id, stripe_payout_id: po), nil).payout
    expect(paid.status).to eq(:PAYOUT_STATUS_PAID)

    explained = service.explain_payout(v1::ExplainPayoutRequest.new(payout_id: payout.id), nil)
    expect(explained.complete).to be(true)
    expect(explained.components.map(&:amount_minor)).to eq([1_200])
    expect(explained.summary).to have_attributes(other_minor: 1_200, transaction_count: 1)
    expect(explained.payout.paid_at).not_to be_empty

    page = service.list_payout_transactions(v1::ListPayoutTransactionsRequest.new(payout_id: payout.id), nil)
    expect(page.payout.merchant_id).to eq(merchant)
    expect(page.transactions.map { [it.type, it.net_minor] }).to eq([["adjustment", 1_200]])
  end

  it "reports a skip with a reason, and maps errors to status codes" do
    create
    expect(create.skipped_reason).to include("below the minimum")
    expect { service.get_payout(v1::GetPayoutRequest.new(id: SecureRandom.uuid), nil) }.to raise_error(GRPC::NotFound)

    payout_id = Payouts.find!(db, db[Payouts::PAYOUTS].where(merchant_id: merchant).get(:id))[:id]
    request = v1::MarkPayoutPaidRequest.new(payout_id:, stripe_payout_id: "po_x")
    expect { service.mark_payout_paid(request, nil) }.to raise_error(GRPC::FailedPrecondition, /PENDING/)
    expect { service.release_payout(v1::ReleasePayoutRequest.new(payout_id:, stripe_reversal_id: "trr_x"), nil) }
      .to raise_error(GRPC::InvalidArgument)
  end
end
