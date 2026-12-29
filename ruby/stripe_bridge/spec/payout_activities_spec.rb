# frozen_string_literal: true

require_relative "spec_helper"

RSpec.describe "Stripe payout activities" do # rubocop:disable RSpec/DescribeClass
  let(:transfers) { instance_double(Stripe::TransferService, reversals:) }
  let(:reversals) { instance_double(Stripe::TransferReversalService) }
  let(:payouts) { instance_double(Stripe::PayoutService) }
  let(:client) { instance_double(Stripe::StripeClient, v1: instance_double(Stripe::V1Services, transfers:, payouts:)) }
  let(:payout_id) { "5f0c3e0b-9d0c-4bb5-9a51-2f1f6e0f5a10" }
  let(:input) do
    { "payout_id" => payout_id, "workflow_id" => "payout-m-USD-2026-12-06", "amount_minor" => 4_500, "currency" => "USD",
      "stripe_account_id" => "acct_1" }
  end
  let(:metadata) { { jwallet_payout_id: payout_id, jwallet_workflow_id: "payout-m-USD-2026-12-06" } }

  def obj(klass, **fields) = klass.construct_from({ amount: 4_500, currency: "usd" }.merge(fields))
  def list(*items) = Stripe::ListObject.construct_from({ object: "list", data: items.map(&:to_hash) })

  describe Jwallet::StripeBridge::Activities::CreateTransfer do
    subject(:activity) { described_class.new(client:) }

    it "creates the transfer with a key and group derived from the payout" do
      allow(transfers).to receive_messages(list: list, create: obj(Stripe::Transfer, id: "tr_1", object: "transfer"))

      expect(activity.execute(input)).to include("id" => "tr_1")
      expect(transfers).to have_received(:create).with(
        { amount: 4_500, currency: "usd", destination: "acct_1", transfer_group: payout_id, metadata: },
        { idempotency_key: "payout:#{payout_id}:transfer" }
      )
    end

    it "uses a new key when asking again after a refusal, because Stripe replays a refusal to the same key" do
      allow(transfers).to receive_messages(list: list, create: obj(Stripe::Transfer, id: "tr_1", object: "transfer"))

      activity.execute(input.merge("ask" => 2))
      expect(transfers).to have_received(:create).with(anything, { idempotency_key: "payout:#{payout_id}:transfer:2" })
    end

    it "returns the transfer already made for this payout instead of sending another" do
      found = obj(Stripe::Transfer, id: "tr_old", object: "transfer", metadata: { jwallet_payout_id: payout_id })
      allow(transfers).to receive(:list).with({ transfer_group: payout_id, limit: 10 }, {}).and_return(list(found))
      allow(transfers).to receive(:create)

      expect(activity.execute(input)).to include("id" => "tr_old")
      expect(transfers).not_to have_received(:create)
    end

    it "refuses, without retry, a found transfer with a different amount" do
      found = obj(Stripe::Transfer, id: "tr_old", object: "transfer", amount: 1, metadata: { jwallet_payout_id: payout_id })
      allow(transfers).to receive(:list).and_return(list(found))
      expect { activity.execute(input) }.to raise_error(Temporalio::Error::ApplicationError) { |e|
        expect([e.type, e.retryable?]).to eq(["StripeReferenceMismatch", false])
      }
    end

    it "reports Stripe's refusal as non-retryable and network trouble as transient" do
      allow(transfers).to receive(:list).and_return(list)
      allow(transfers).to receive(:create).and_raise(
        stripe_error(Stripe::InvalidRequestError, 400, { type: "invalid_request_error", code: "balance_insufficient" })
      )
      expect { activity.execute(input) }.to raise_error(Temporalio::Error::ApplicationError) { |e| expect(e.type).to eq("StripeInvalidRequest") }

      allow(transfers).to receive(:create).and_raise(Stripe::APIConnectionError.new("timeout"))
      expect { activity.execute(input) }.to raise_error(Temporalio::Error::ApplicationError) { |e| expect(e.type).to eq("StripeTransient") }
    end
  end

  describe Jwallet::StripeBridge::Activities::CreatePayout do
    subject(:activity) { described_class.new(client:) }

    it "creates a manual payout on the connected account" do
      allow(payouts).to receive_messages(list: list, create: obj(Stripe::Payout, id: "po_1", object: "payout", status: "pending"))

      expect(activity.execute(input)).to include("id" => "po_1", "status" => "pending")
      expect(payouts).to have_received(:list).with({ limit: 100 }, { stripe_account: "acct_1" })
      expect(payouts).to have_received(:create).with(
        hash_including(amount: 4_500, currency: "usd", metadata:),
        { idempotency_key: "payout:#{payout_id}:payout", stripe_account: "acct_1" }
      )
    end

    it "sends an instant payout to the bank account it was promised to, under a key of its own" do
      allow(payouts).to receive_messages(list: list, create: obj(Stripe::Payout, id: "po_1", object: "payout", status: "pending"))

      activity.execute(input.merge("method" => "instant", "bank_account_id" => "ba_1"))
      expect(payouts).to have_received(:create).with(
        hash_including(method: "instant", destination: "ba_1"),
        { idempotency_key: "payout:#{payout_id}:payout:instant", stripe_account: "acct_1" }
      )
    end

    it "does not take the instant payout that failed for the standard one that takes over" do
      failed = obj(Stripe::Payout, id: "po_fast", object: "payout", status: "failed", method: "instant",
                                   metadata: { jwallet_payout_id: payout_id })
      allow(payouts).to receive_messages(list: list(failed), create: obj(Stripe::Payout, id: "po_2", object: "payout"))

      expect(activity.execute(input.merge("method" => "standard", "bank_account_id" => ""))).to include("id" => "po_2")
      expect(payouts).to have_received(:create).with(hash_excluding(:method, :destination),
                                                     { idempotency_key: "payout:#{payout_id}:payout", stripe_account: "acct_1" })
      expect(activity.execute(input.merge("method" => "instant"))).to include("id" => "po_fast")
    end

    it "returns the payout already made for this payout" do
      found = obj(Stripe::Payout, id: "po_old", object: "payout", status: "paid", metadata: { jwallet_payout_id: payout_id })
      other = obj(Stripe::Payout, id: "po_x", object: "payout", metadata: { jwallet_payout_id: "someone-else" })
      allow(payouts).to receive(:list).and_return(list(other, found))
      allow(payouts).to receive(:create)

      expect(activity.execute(input)).to include("id" => "po_old", "status" => "paid")
      expect(payouts).not_to have_received(:create)
    end
  end

  describe Jwallet::StripeBridge::Activities::RetrievePayout do
    it "reads the payout from the connected account" do
      allow(payouts).to receive(:retrieve).with("po_1", {}, { stripe_account: "acct_1" })
                                          .and_return(obj(Stripe::Payout, id: "po_1", object: "payout", status: "failed",
                                                                          failure_code: "account_closed"))
      result = described_class.new(client:).execute("stripe_payout_id" => "po_1", "stripe_account_id" => "acct_1")
      expect(result).to include("status" => "failed", "failure_code" => "account_closed")
    end
  end

  describe Jwallet::StripeBridge::Activities::CreateTransferReversal do
    subject(:activity) { described_class.new(client:) }

    let(:reversal_input) { input.merge("stripe_transfer_id" => "tr_1") }

    it "reverses the transfer once, keyed by the payout" do
      allow(reversals).to receive_messages(list: list,
                                           create: obj(Stripe::TransferReversal,
                                                       id: "trr_1", object: "transfer_reversal"))

      expect(activity.execute(reversal_input)).to include("id" => "trr_1")
      expect(reversals).to have_received(:create).with("tr_1", { amount: 4_500, metadata: },
                                                       { idempotency_key: "payout:#{payout_id}:reversal" })
    end

    it "returns an existing reversal for this payout" do
      found = obj(Stripe::TransferReversal, id: "trr_old", object: "transfer_reversal",
                                            metadata: { jwallet_payout_id: payout_id })
      allow(reversals).to receive(:list).with("tr_1", { limit: 100 }, {}).and_return(list(found))
      allow(reversals).to receive(:create)

      expect(activity.execute(reversal_input)).to include("id" => "trr_old")
      expect(reversals).not_to have_received(:create)
    end
  end
end
