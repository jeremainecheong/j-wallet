# frozen_string_literal: true

require "jwallet/core/funding_service"

RSpec.describe Jwallet::Core::FundingService, :db do
  def v1 = Jwallet::Core::V1
  def idem = v1::IdempotencyContext.new(actor: "spec", key: SecureRandom.uuid)

  subject(:funding) { described_class.new(db:) }

  let(:buyer_id) { SecureRandom.uuid }
  let(:wallet) { Wallet.open(db, owner_id: buyer_id, currency: "USD") }
  let(:order_id) { new_order(new_merchant(fee_bps: 100), 10_000) }

  it "plans, approves and executes a split, returning the card leg for PaymentWorkflow" do
    Wallet.fund_for_test(db, actor: "spec", key: SecureRandom.uuid, wallet_id: wallet, amount: usd(6_000))

    options = funding.plan_funding(v1::PlanFundingRequest.new(order_id:, wallet_id: wallet,
                                                              stripe_payment_method_id: "pm_card_visa"), nil).options
    expect(options.map(&:kind)).to eq(%i[FUNDING_PLAN_KIND_SPLIT FUNDING_PLAN_KIND_CARD])

    split = options.first
    funding.approve_funding_plan(
      v1::ApproveFundingPlanRequest.new(idempotency: idem, order_id:, buyer_id:, wallet_id: wallet,
                                        wallet_amount_minor: split.wallet_amount.amount_minor,
                                        stripe_payment_method_id: "pm_card_visa",
                                        card_amount_minor: split.card_amount.amount_minor), nil
    )
    executed = funding.execute_funding_plan(v1::ExecuteFundingPlanRequest.new(idempotency: idem, order_id:), nil)

    expect(executed.plan.status).to eq("EXECUTING")
    expect(executed.card_attempt).to have_attributes(kind: "capture", order_id:, capture_method: "automatic")
    expect(executed.card_attempt.amount.amount_minor).to eq(4_000)
    expect(funding.get_funding_plan(v1::GetFundingPlanRequest.new(order_id:), nil).plan.id).to eq(executed.plan.id)
  end

  it "starts a top-up and maps domain errors to gRPC codes" do
    request = v1::StartTopupRequest.new(idempotency: idem, wallet_id: wallet, stripe_payment_method_id: "pm_card_visa",
                                        amount: v1::Money.new(amount_minor: 500, currency: "USD"))
    started = funding.start_topup(request, nil)
    expect(started.topup.status).to eq("PENDING")
    expect(started.card_attempt).to have_attributes(kind: "topup", order_id: "")
    expect(funding.get_topup(v1::GetTopupRequest.new(id: started.topup.id), nil).topup.id).to eq(started.topup.id)

    expect { funding.get_topup(v1::GetTopupRequest.new(id: SecureRandom.uuid), nil) }.to raise_error(GRPC::NotFound)
    expect { funding.execute_funding_plan(v1::ExecuteFundingPlanRequest.new(idempotency: idem, order_id:), nil) }
      .to raise_error(GRPC::FailedPrecondition)
  end
end
