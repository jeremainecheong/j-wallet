# frozen_string_literal: true

require "json"
require "jwallet/core/card_payments_service"
require "jwallet/core/orders_service"

RSpec.describe Jwallet::Core::CardPaymentsService, :db do
  def v1 = Jwallet::Core::V1
  def idem = v1::IdempotencyContext.new(actor: "spec", key: SecureRandom.uuid)

  subject(:cards) { described_class.new(db:) }

  let(:orders) { Jwallet::Core::OrdersService.new(db:) }
  let(:order_id) { new_order(new_merchant(fee_bps: 100), 5_000, intent: "AUTHORIZE") }

  def intent_json(attempt, status, **extra)
    JSON.generate({ "id" => "pi_#{attempt.attempt_id[0, 8]}", "amount" => 5_000, "currency" => "usd", "status" => status,
                    "amount_capturable" => status == "requires_capture" ? 5_000 : 0,
                    "amount_received" => status == "succeeded" ? 5_000 : 0, "latest_charge" => "ch_1",
                    "metadata" => { "jwallet_attempt_id" => attempt.attempt_id } }.merge(extra))
  end

  def apply(attempt, status, source: "api")
    request = v1::ApplyPaymentIntentRequest.new(attempt_id: attempt.attempt_id, payment_intent_json: intent_json(attempt, status),
                                                source:)
    cards.apply_payment_intent(request, nil).attempt
  end

  it "authorizes, captures through OrdersService.CaptureOrder and completes the order" do
    attempt = cards.start_card_payment(v1::StartCardPaymentRequest.new(idempotency: idem, order_id:,
                                                                       stripe_payment_method_id: "pm_card_visa"), nil).attempt
    expect(attempt).to have_attributes(status: :CARD_PAYMENT_STATUS_PENDING, capture_method: "manual",
                                       amount: v1::Money.new(amount_minor: 5_000, currency: "USD"))

    expect(apply(attempt, "requires_capture").status).to eq(:CARD_PAYMENT_STATUS_AUTHORIZED)
    captured = orders.capture_order(v1::CaptureOrderRequest.new(idempotency: idem, order_id:), nil)
    expect(captured).to have_attributes(payment_attempt_id: attempt.attempt_id, status: "CAPTURE_REQUESTED")

    expect(apply(attempt, "succeeded").status).to eq(:CARD_PAYMENT_STATUS_CAPTURED)
    expect(cards.get_card_payment(v1::GetCardPaymentRequest.new(attempt_id: attempt.attempt_id), nil).attempt.payment_intent_id)
      .to eq("pi_#{attempt.attempt_id[0, 8]}")
    expect(orders.get_order(v1::GetOrderRequest.new(id: order_id), nil).order.status).to eq(:ORDER_STATUS_COMPLETED)
  end

  it "maps unknown outcomes, failures and bad input to the right status codes" do
    attempt = cards.start_card_payment(v1::StartCardPaymentRequest.new(idempotency: idem, order_id:,
                                                                       stripe_payment_method_id: "pm_card_visa"), nil).attempt
    unknown = cards.mark_outcome_unknown(v1::MarkOutcomeUnknownRequest.new(attempt_id: attempt.attempt_id, reason: "timeout"),
                                         nil)
    expect(unknown.attempt.status).to eq(:CARD_PAYMENT_STATUS_UNKNOWN)

    expect { apply(attempt, "succeeded", source: "carrier pigeon") }.to raise_error(GRPC::InvalidArgument, /source/)
    expect { cards.get_card_payment(v1::GetCardPaymentRequest.new(attempt_id: SecureRandom.uuid), nil) }.to raise_error(GRPC::NotFound)
    expect { cards.void_card_authorization(v1::VoidCardAuthorizationRequest.new(idempotency: idem, order_id:), nil) }
      .to raise_error(GRPC::FailedPrecondition)

    failed = cards.fail_card_payment(v1::FailCardPaymentRequest.new(attempt_id: attempt.attempt_id, code: "resource_missing"),
                                     nil)
    expect(failed.attempt.status).to eq(:CARD_PAYMENT_STATUS_FAILED)
  end

  it "returns no attempt for a Stripe event that is not about a card attempt" do
    db[Payments::CardPayments::STRIPE_EVENTS].insert(stripe_event_id: "evt_other_#{SecureRandom.hex(4)}", type: "payout.paid",
                                                     object_id: "po_1", payload: Sequel.cast("{}", :jsonb))
    event_id = db[Payments::CardPayments::STRIPE_EVENTS].where(type: "payout.paid").get(:stripe_event_id)
    expect(cards.apply_stripe_event(v1::ApplyStripeEventRequest.new(stripe_event_id: event_id), nil).attempt).to be_nil
  end

  it "finds an order's latest attempt by order id" do
    lookup = ->(id) { cards.get_card_payment(v1::GetCardPaymentRequest.new(order_id: id), nil).attempt }
    expect { lookup.call(order_id) }.to raise_error(GRPC::NotFound)

    attempt = cards.start_card_payment(v1::StartCardPaymentRequest.new(idempotency: idem, order_id:,
                                                                       stripe_payment_method_id: "pm_card_visa"), nil).attempt
    expect(lookup.call(order_id).attempt_id).to eq(attempt.attempt_id)
  end
end
