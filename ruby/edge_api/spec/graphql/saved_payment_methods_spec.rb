# frozen_string_literal: true

require "rails_helper"
require_relative "support"

RSpec.describe Mutations::SavePaymentMethod do
  include BuyerGraphqlHelpers

  def v1 = Jwallet::Core::V1

  let(:card_id) { "3c2b1a09-8f7e-4d6c-9b5a-4f3e2d1c0b9a" }
  let(:card) do
    v1::SavedPaymentMethod.new(id: card_id, stripe_payment_method_id: "pm_saved", brand: "visa", last4: "4242",
                               exp_month: 12, exp_year: 2034, is_default: true)
  end
  let(:save_mutation) do
    "mutation($input: SavePaymentMethodInput!) { savePaymentMethod(input: $input) { paymentMethod { id brand last4 isDefault } " \
      "errors { code message } } }"
  end

  def save_input(key: "k-1") = { "input" => { "stripePaymentMethodId" => "pm_card_visa", "idempotencyKey" => key } }

  it "saves a card through the SaveCard workflow" do
    allow(saved_cards).to receive(:save).and_return(
      "id" => card_id, "brand" => "visa", "last4" => "4242", "exp_month" => 12, "exp_year" => 2034, "is_default" => true
    )
    payload = run_graphql(save_mutation, variables: save_input).dig("data", "savePaymentMethod")

    expect(payload).to eq("paymentMethod" => { "id" => card_id, "brand" => "visa", "last4" => "4242", "isDefault" => true },
                          "errors" => [])
    expect(saved_cards).to have_received(:save).with(buyer_id: BuyerGraphqlHelpers::BUYER_ID, payment_method_id: "pm_card_visa",
                                                     key: "k-1")
  end

  it "reports a refused card, a slow save and a malformed key" do
    allow(saved_cards).to receive(:save).and_raise(SavedCardWorkflows::CardRefused, "Your card has expired.")
    payload = run_graphql(save_mutation, variables: save_input).dig("data", "savePaymentMethod")
    expect(payload["errors"]).to eq([{ "code" => "CARD_DECLINED", "message" => "Your card has expired." }])

    allow(saved_cards).to receive(:save).and_raise(SavedCardWorkflows::StillSaving)
    expect(run_graphql(save_mutation, variables: save_input).dig("data", "savePaymentMethod", "errors", 0, "code")).to eq("RETRY")

    expect(run_graphql(save_mutation, variables: save_input(key: "../x")).dig("data", "savePaymentMethod", "errors", 0, "code"))
      .to eq("INVALID")
  end

  it "lists, re-orders and removes saved cards" do
    removed = v1::SavedPaymentMethodResponse.new(payment_method: card)
    allow(buyers_stub).to receive_messages(
      list_saved_payment_methods: v1::ListSavedPaymentMethodsResponse.new(payment_methods: [card]),
      remove_saved_payment_method: removed
    )
    cards = run_graphql("{ viewer { paymentMethods { id brand isDefault } } }").dig("data", "viewer", "paymentMethods")
    expect(cards).to eq([{ "id" => card_id, "brand" => "visa", "isDefault" => true }])

    allow(buyers_stub).to receive(:set_default_payment_method)
      .with(having_attributes(buyer_id: BuyerGraphqlHelpers::BUYER_ID, saved_payment_method_id: card_id), anything)
      .and_return(v1::SavedPaymentMethodResponse.new(payment_method: card))
    result = run_graphql("mutation { setDefaultPaymentMethod(input: { id: \"#{card_id}\" }) { errors { code } } }")
    expect(result.dig("data", "setDefaultPaymentMethod", "errors")).to eq([])

    allow(saved_cards).to receive(:remove)
    run_graphql("mutation { removePaymentMethod(input: { id: \"#{card_id}\" }) { errors { code } } }")
    expect(saved_cards).to have_received(:remove).with(saved_card_id: card_id, payment_method_id: "pm_saved")

    allow(buyers_stub).to receive(:remove_saved_payment_method).and_raise(GRPC::NotFound.new("nope"))
    result = run_graphql("mutation { removePaymentMethod(input: { id: \"#{card_id}\" }) { errors { code } } }")
    expect(result.dig("data", "removePaymentMethod", "errors")).to eq([{ "code" => "NOT_FOUND" }])
  end

  describe "paying with a saved card" do
    let(:approve) do
      "mutation($input: ApproveOrderInput!) { approveOrder(input: $input) { paymentAttempt { id } errors { code message } } }"
    end

    it "charges the card to the buyer's Customer" do
      stub_order
      allow(buyers_stub).to receive(:get_saved_payment_method)
        .with(having_attributes(buyer_id: BuyerGraphqlHelpers::BUYER_ID, saved_payment_method_id: card_id), anything)
        .and_return(v1::SavedPaymentMethodResponse.new(payment_method: card, stripe_customer_id: "cus_ana"))
      allow(card_payments_stub).to receive(:start_card_payment)
        .and_return(v1::StartCardPaymentResponse.new(attempt: attempt_proto))
      input = { "orderId" => BuyerGraphqlHelpers::ORDER_ID, "fundingKind" => "CARD", "idempotencyKey" => "k",
                "savedPaymentMethodId" => card_id }

      expect(run_graphql(approve, variables: { "input" => input }).dig("data", "approveOrder", "errors")).to eq([])
      expect(card_payments_stub).to have_received(:start_card_payment)
        .with(having_attributes(stripe_payment_method_id: "pm_saved", stripe_customer_id: "cus_ana"), anything)
    end

    it "refuses a card that is not the buyer's" do
      stub_order
      allow(buyers_stub).to receive(:get_saved_payment_method).and_raise(GRPC::NotFound.new("nope"))
      input = { "orderId" => BuyerGraphqlHelpers::ORDER_ID, "fundingKind" => "CARD", "idempotencyKey" => "k",
                "savedPaymentMethodId" => card_id }

      expect(run_graphql(approve, variables: { "input" => input }).dig("data", "approveOrder", "errors", 0, "code"))
        .to eq("NOT_FOUND")
    end
  end
end
