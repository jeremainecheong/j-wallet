# frozen_string_literal: true

require_relative "support"

RSpec.describe "Query.sealedReceipt" do # rubocop:disable RSpec/DescribeClass
  include BuyerGraphqlHelpers

  let(:v1) { Jwallet::Core::V1 }
  let(:order_id) { BuyerGraphqlHelpers::ORDER_ID }

  before { allow(ledger_log_stub).to receive(:get_receipt).and_return(v1::Receipt.new(receipt: "{}")) }

  def ask(arguments, **) = run_graphql("{ sealedReceipt(#{arguments}) { receipt } }", **)

  it "asks for a signed-in buyer as that buyer" do
    expect(ask("orderId: \"#{order_id}\"").dig("data", "sealedReceipt")).to eq("receipt" => "{}")
    expect(ledger_log_stub).to have_received(:get_receipt)
      .with(have_attributes(order_id:, buyer_id: BuyerGraphqlHelpers::BUYER_ID, guest: false), any_args)
  end

  it "asks for a guest with the token of their payment, and for nobody who only knows the order" do
    allow(card_payments_stub).to receive(:get_card_payment)
      .and_return(v1::GetCardPaymentResponse.new(attempt: attempt_proto(buyer_id: "")))
    ask("guestToken: \"#{guest_tokens.issue(BuyerGraphqlHelpers::ATTEMPT_ID)}\"", buyer_id: nil)
    expect(ledger_log_stub).to have_received(:get_receipt).with(have_attributes(order_id:, buyer_id: "", guest: true), any_args)

    expect(ask("guestToken: \"nope\", orderId: \"#{order_id}\"", buyer_id: nil)).to eq("data" => { "sealedReceipt" => nil })
    expect(ask("orderId: \"#{order_id}\"", buyer_id: nil)["errors"]).not_to be_empty
    expect(ledger_log_stub).to have_received(:get_receipt).once
  end

  it "is null when it is not theirs, and has no receipt until it is sealed" do
    allow(ledger_log_stub).to receive(:get_receipt).and_return(v1::Receipt.new)
    expect(ask("journalId: \"#{order_id}\"").dig("data", "sealedReceipt")).to eq("receipt" => nil)
    allow(ledger_log_stub).to receive(:get_receipt).and_raise(GRPC::NotFound)
    expect(ask("journalId: \"#{order_id}\"")).to eq("data" => { "sealedReceipt" => nil })
  end
end
