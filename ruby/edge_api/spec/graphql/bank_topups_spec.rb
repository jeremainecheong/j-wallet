# frozen_string_literal: true

require "rails_helper"
require_relative "support"

# Bank accounts and top-ups from them, as the wallet app asks for them.
RSpec.describe BankFunding do
  include BuyerGraphqlHelpers

  let(:v1) { Jwallet::Core::V1 }
  let(:bank_id) { "3c2b1a09-8f7e-4d6c-9b5a-4f3e2d1c0b9a" }
  let(:account) do
    v1::BankAccount.new(id: bank_id, bank_name: "Harbor Bank", last4: "6789", account_type: "checking",
                        stripe_payment_method_id: "pm_bank", instant_left: usd(4_000), instant_limit: usd(10_000))
  end
  let(:topup) do
    v1::Topup.new(id: "topup-1", wallet_id: BuyerGraphqlHelpers::WALLET_ID, amount: usd(20_000), status: "PENDING",
                  payment_attempt_id: BuyerGraphqlHelpers::ATTEMPT_ID, created_at: "2026-12-29T08:00:00Z", method: "BANK",
                  bank_name: "Harbor Bank", bank_last4: "6789", advanced: usd(6_000), expected_on: "2027-01-05", auto: true)
  end

  before { stub_wallet(balance: 0) }

  def mutate(name, input, fields: "")
    query = "mutation($input: #{name.upcase_first}Input!) { #{name}(input: $input) { #{fields} errors { code message } } }"
    run_graphql(query, variables: { "input" => input }).dig("data", name)
  end

  it "shows accounts, money on its way and what is owed" do
    auto = v1::AutoTopup.new(bank_account_id: bank_id, threshold: usd(2_000), amount: usd(5_000), monthly_cap: usd(20_000),
                             skipped_reason: "monthly_limit")
    funding = v1::GetBankFundingResponse.new(accounts: [account], arrives_on: "2027-01-05", held: usd(6_000),
                                             owed: usd(0), incoming: [topup], unpaid: [topup], auto_topup: auto)
    own = having_attributes(wallet_id: BuyerGraphqlHelpers::WALLET_ID)
    allow(bank_topups_stub).to receive(:get_bank_funding).with(own, anything).and_return(funding)
    bank = run_graphql(<<~GRAPHQL).dig("data", "viewer", "wallet", "bank")
      { viewer { wallet { bank {
        arrivesOn held { amountMinor } owed { amountMinor }
        accounts { bankName last4 blocked instantLeft { amountMinor } }
        unpaid { bankLast4 }
        incoming { bankName usableNow { amountMinor } arrivesOn automatic createdAt }
        autoTopUp { threshold { amountMinor } paused reachedMonthlyCap }
      } } } }
    GRAPHQL

    expect(bank).to eq(
      "arrivesOn" => "2027-01-05", "held" => { "amountMinor" => "6000" }, "owed" => { "amountMinor" => "0" },
      "accounts" => [{ "bankName" => "Harbor Bank", "last4" => "6789", "blocked" => false,
                       "instantLeft" => { "amountMinor" => "4000" } }],
      "unpaid" => [{ "bankLast4" => "6789" }],
      "incoming" => [{ "bankName" => "Harbor Bank", "usableNow" => { "amountMinor" => "6000" }, "arrivesOn" => "2027-01-05",
                       "automatic" => true, "createdAt" => "2026-12-29T08:00:00Z" }],
      "autoTopUp" => { "threshold" => { "amountMinor" => "2000" }, "paused" => false, "reachedMonthlyCap" => true }
    )
  end

  describe "linkBankAccount" do
    let(:input) { { "stripePaymentMethodId" => "pm_usBankAccount_success", "idempotencyKey" => "k-1" } }

    it "links through the workflow, saying from where the buyer agreed" do
      allow(saved_cards).to receive(:link_bank).and_return("id" => bank_id)

      expect(mutate("linkBankAccount", input, fields: "bankAccountId")).to eq("bankAccountId" => bank_id, "errors" => [])
      expect(saved_cards).to have_received(:link_bank).with(
        buyer_id: BuyerGraphqlHelpers::BUYER_ID, payment_method_id: "pm_usBankAccount_success", key: "k-1",
        ip_address: "203.0.113.1", user_agent: "Safari"
      )
    end

    it "passes on why an account was refused" do
      allow(saved_cards).to receive(:link_bank).and_raise(SavedCardWorkflows::CardRefused, "You can link up to 3 accounts.")

      expect(mutate("linkBankAccount", input)["errors"])
        .to eq([{ "code" => "BANK_ACCOUNT_REFUSED", "message" => "You can link up to 3 accounts." }])
    end
  end

  describe "topUpFromBank" do
    let(:input) { { "bankAccountId" => bank_id, "amountMinor" => "20000", "idempotencyKey" => "t-1" } }
    let(:attempt) { v1::CardAttemptToRun.new(attempt_id: BuyerGraphqlHelpers::ATTEMPT_ID, payment_type: "us_bank_account") }

    it "starts the top-up and its workflow" do
      allow(bank_topups_stub).to receive(:start_bank_topup).and_return(v1::StartTopupResponse.new(topup:, card_attempt: attempt))

      expect(mutate("topUpFromBank", input, fields: "topup { id status }"))
        .to eq("topup" => { "id" => "topup-1", "status" => "PENDING" }, "errors" => [])
      expect(workflows).to have_received(:start).with(attempt)
    end

    { "money_owed" => "MONEY_OWED", "bank_account_blocked" => "BANK_ACCOUNT_REFUSED",
      "too_many_bank_topups" => "LIMIT_EXCEEDED" }.each do |refusal, code|
      it "answers #{code} for #{refusal}" do
        allow(bank_topups_stub).to receive(:start_bank_topup).and_raise(refused(refusal, "No."))
        expect(mutate("topUpFromBank", input)["errors"]).to eq([{ "code" => code, "message" => "No." }])
        expect(workflows).not_to have_received(:start)
      end
    end
  end

  it "removes an account, also when Stripe cannot be told" do
    allow(bank_topups_stub).to receive(:remove_bank_account).and_return(v1::BankAccountResponse.new(bank_account: account))
    allow(saved_cards).to receive(:remove).and_raise(Temporalio::Error::RPCError.new("down", code: 14, raw_grpc_status: nil))

    expect(mutate("removeBankAccount", { "id" => bank_id })).to eq("errors" => [])
    expect(saved_cards).to have_received(:remove).with(saved_card_id: bank_id, payment_method_id: "pm_bank")
  end

  it "turns automatic top-ups on and off" do
    allow(bank_topups_stub).to receive_messages(
      set_auto_topup: v1::AutoTopupResponse.new(auto_topup: v1::AutoTopup.new(amount: usd(5_000))),
      turn_off_auto_topup: v1::AutoTopupResponse.new
    )
    rule = { "bankAccountId" => bank_id, "thresholdMinor" => "2000", "amountMinor" => "5000", "monthlyCapMinor" => "20000" }

    expect(mutate("setAutoTopUp", rule, fields: "autoTopUp { amount { amountMinor } }"))
      .to eq("autoTopUp" => { "amount" => { "amountMinor" => "5000" } }, "errors" => [])
    expect(bank_topups_stub).to have_received(:set_auto_topup)
      .with(having_attributes(threshold_minor: 2_000, amount_minor: 5_000, monthly_cap_minor: 20_000), anything)
    expect(mutate("turnOffAutoTopUp", {})).to eq("errors" => [])
  end

  it "takes a saved card for automatic top-ups" do
    auto = v1::AutoTopup.new(card_id: "card-1", amount: usd(5_000), paused: true, paused_reason: "card_declined")
    allow(bank_topups_stub).to receive(:set_auto_topup).with(having_attributes(card_id: "card-1", bank_account_id: ""), anything)
                                                       .and_return(v1::AutoTopupResponse.new(auto_topup: auto))
    rule = { "cardId" => "card-1", "thresholdMinor" => "2000", "amountMinor" => "5000", "monthlyCapMinor" => "20000" }
    expect(mutate("setAutoTopUp", rule, fields: "autoTopUp { bankAccountId cardId pausedReason }")["autoTopUp"])
      .to eq("bankAccountId" => nil, "cardId" => "card-1", "pausedReason" => "card_declined")
  end
end
