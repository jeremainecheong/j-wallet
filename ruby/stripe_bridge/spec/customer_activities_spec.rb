# frozen_string_literal: true

require_relative "spec_helper"

RSpec.describe Jwallet::StripeBridge::Activities::AttachPaymentMethod do
  let(:customers) { instance_double(Stripe::CustomerService) }
  let(:payment_methods) { instance_double(Stripe::PaymentMethodService) }
  let(:client) { instance_double(Stripe::StripeClient, v1: instance_double(Stripe::V1Services, customers:, payment_methods:)) }
  let(:buyer_id) { "7d5c1a2e-3f4b-4c5d-8e9f-0a1b2c3d4e5f" }

  def payment_method(**fields)
    Stripe::PaymentMethod.construct_from(
      { id: "pm_saved", object: "payment_method", type: "card",
        card: { brand: "visa", last4: "4242", exp_month: 12, exp_year: 2034 } }.merge(fields)
    )
  end

  it "creates the buyer's Customer with core's durable key" do
    allow(customers).to receive(:create).and_return(Stripe::Customer.construct_from(id: "cus_1", object: "customer"))
    input = { "buyer_id" => buyer_id, "email" => "ana@example.com",
              "customer_idempotency_key" => "jwallet-buyer-customer-#{buyer_id}" }

    expect(Jwallet::StripeBridge::Activities::CreateCustomer.new(client:).execute(input)).to eq("customer_id" => "cus_1")
    expect(customers).to have_received(:create)
      .with({ email: "ana@example.com",
              metadata: { jwallet_buyer_id: buyer_id } }, { idempotency_key: "jwallet-buyer-customer-#{buyer_id}" })
  end

  it "attaches a card and returns what J-Wallet stores" do
    allow(payment_methods).to receive(:attach).and_return(payment_method)
    input = { "payment_method_id" => "pm_card_visa", "customer_id" => "cus_1", "idempotency_key" => "save-card-1" }

    expect(described_class.new(client:).execute(input))
      .to eq("payment_method_id" => "pm_saved", "brand" => "visa", "last4" => "4242", "exp_month" => 12, "exp_year" => 2034)
    expect(payment_methods).to have_received(:attach).with("pm_card_visa", { customer: "cus_1" },
                                                           { idempotency_key: "save-card-1" })
  end

  it "fails without retry when the card is refused" do
    allow(payment_methods).to receive(:attach).and_raise(Stripe::CardError.new("Your card has expired.", "exp_year",
                                                                               code: "expired_card"))
    input = { "payment_method_id" => "pm_card_chargeDeclinedExpiredCard", "customer_id" => "cus_1", "idempotency_key" => "k" }

    expect { described_class.new(client:).execute(input) }
      .to raise_error(Temporalio::Error::ApplicationError) { |e| expect([e.type, e.non_retryable]).to eq(["StripeCardError", true]) }
  end

  it "deletes a Customer, and treats one that is gone as deleted" do
    allow(customers).to receive(:delete).and_return(Stripe::Customer.construct_from(id: "cus_1", deleted: true))
    activity = Jwallet::StripeBridge::Activities::DeleteCustomer.new(client:)
    expect(activity.execute({ "customer_id" => "cus_1" })).to eq("deleted" => true)

    allow(customers).to receive(:delete).and_raise(Stripe::InvalidRequestError.new("No such customer: 'cus_1'", "id"))
    expect(activity.execute({ "customer_id" => "cus_1" })).to eq("deleted" => true)
  end

  it "treats detaching a detached card as done" do
    allow(payment_methods).to receive(:detach)
      .and_raise(Stripe::InvalidRequestError.new("The payment method you provided is not attached to a customer", nil))

    expect(Jwallet::StripeBridge::Activities::DetachPaymentMethod.new(client:).execute({ "payment_method_id" => "pm_saved" }))
      .to eq("detached" => true)
  end
end
