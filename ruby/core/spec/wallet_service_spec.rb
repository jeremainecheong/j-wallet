# frozen_string_literal: true

require "jwallet/core/wallet_service"

RSpec.describe Jwallet::Core::WalletService, :db do
  def v1 = described_class::V1

  subject(:service) { described_class.new(db:, allow_test_funding: true) }

  def idem = v1::IdempotencyContext.new(actor: "spec", key: SecureRandom.uuid)
  def money(amount) = v1::Money.new(amount_minor: amount, currency: "USD")

  def open_wallet
    owner_id = SecureRandom.uuid
    Identity.verify_for_test(db, actor: "spec", key: SecureRandom.uuid, buyer_id: owner_id)
    service.open_wallet(v1::OpenWalletRequest.new(owner_id:, currency: "USD"), nil).wallet_id
  end

  it "opens, funds, transfers and reports balances" do
    alice = open_wallet
    bob = open_wallet
    service.fund_for_test(v1::FundForTestRequest.new(idempotency: idem, wallet_id: alice, amount: money(5_000)), nil)
    response = service.transfer(
      v1::TransferRequest.new(idempotency: idem, from_wallet_id: alice, to_wallet_id: bob, amount: money(1_200)), nil
    )

    expect(response.transfer_id).not_to be_empty
    balance = service.get_balance(v1::GetBalanceRequest.new(wallet_id: bob), nil)
    expect(balance.available).to eq(money(1_200))
  end

  it "maps domain errors to gRPC status codes" do
    alice = open_wallet
    bob = open_wallet
    overdraw = v1::TransferRequest.new(idempotency: idem, from_wallet_id: alice, to_wallet_id: bob, amount: money(1))
    expect { service.transfer(overdraw, nil) }.to raise_error(GRPC::FailedPrecondition)
    expect { service.get_balance(v1::GetBalanceRequest.new(wallet_id: SecureRandom.uuid), nil) }.to raise_error(GRPC::NotFound)
    no_key = v1::TransferRequest.new(from_wallet_id: alice, to_wallet_id: bob, amount: money(1))
    expect { service.transfer(no_key, nil) }.to raise_error(GRPC::InvalidArgument, /idempotency/)
  end

  it "refuses test funding unless the server enables it" do
    locked = described_class.new(db:, allow_test_funding: false)
    request = v1::FundForTestRequest.new(idempotency: idem, wallet_id: open_wallet, amount: money(1))
    expect { locked.fund_for_test(request, nil) }.to raise_error(GRPC::PermissionDenied)
  end
end
