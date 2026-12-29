# frozen_string_literal: true

require "jwallet/core/money_requests_service"

RSpec.describe Jwallet::Core::MoneyRequestsService, :db do
  let(:v1) { Jwallet::Core::V1 }
  let(:service) { described_class.new(db:) }
  let(:asker) { buyer }
  let(:payer) { buyer(balance: 1_000) }

  def buyer(balance: 0)
    owner_id = SecureRandom.uuid
    email = "#{owner_id[0, 8]}@example.com"
    db[BuyerAccounts::ACCOUNTS].insert(buyer_id: owner_id, email:)
    new_wallet(balance:, owner_id:)
    { id: owner_id, email: }
  end

  def context = v1::IdempotencyContext.new(actor: "spec", key: SecureRandom.uuid)

  def create(amount)
    share = v1::ShareInput.new(email: payer[:email], amount_minor: amount)
    total = v1::Money.new(amount_minor: amount + 1, currency: "USD")
    service.create_ask(v1::CreateAskRequest.new(idempotency: context, requester_id: asker[:id], shares: [share], note: "Tickets",
                                                total:, own_share_minor: 1), nil).ask
  end

  def pay(id) = service.pay_money_request(v1::PayMoneyRequestRequest.new(idempotency: context, id:, buyer_id: payer[:id]), nil)

  def code
    yield
    nil
  rescue GRPC::BadStatus => e
    e.metadata["error-code"]
  end

  it "carries a request from asking to paid" do
    ask = create(600)
    expect(ask.shares.first.to_h).to include(email: payer[:email], status: :MONEY_REQUEST_STATUS_OPEN)
    expect(ask.shares.first.remind_from.seconds).to be_within(60).of(Time.now.to_i + 86_400)
    expect(ask.own_share.amount_minor).to eq(1)

    waiting = service.list_incoming(v1::ListIncomingRequest.new(buyer_id: payer[:id]), nil).requests
    expect(waiting.first.to_h).to include(note: "Tickets", requester_email: asker[:email], for_viewer: true)
    pay(waiting.first.id)
    listed = service.list_asks(v1::ListAsksRequest.new(requester_id: asker[:id]), nil).asks.first
    expect(listed.shares.first.status).to eq(:MONEY_REQUEST_STATUS_PAID)
  end

  it "gives each refusal its own code" do
    id = create(600).shares.first.id
    expect(code { create(5_000).then { pay(it.shares.first.id) } }).to eq("insufficient_funds")
    expect(code { service.remind_money_request(v1::RemindMoneyRequestRequest.new(id:, requester_id: asker[:id]), nil) })
      .to eq("reminder_too_soon")
    service.decline_money_request(v1::DeclineMoneyRequestRequest.new(id:, block: true), nil)
    expect(code { pay(id) }).to eq("request_closed")
    expect(code { pay(SecureRandom.uuid) }).to eq("resource_missing")
    expect(code { create(0) }).to eq("parameter_invalid")
    blocked = service.list_blocked_requesters(v1::ListBlockedRequestersRequest.new(buyer_id: payer[:id]), nil).blocked
    expect(blocked.map(&:email)).to eq([asker[:email]])
  end
end
