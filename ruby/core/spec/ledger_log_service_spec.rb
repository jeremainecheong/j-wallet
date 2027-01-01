# frozen_string_literal: true

require "json"
require "jwallet/core/ledger_log_service"

RSpec.describe Jwallet::Core::LedgerLogService, :db do
  let(:v1) { Jwallet::Core::V1 }
  let(:service) { described_class.new(db:) }
  let(:merchant_id) { new_merchant(fee_bps: 390) }
  let(:order_id) { new_order(merchant_id, 5000) }
  let(:wallet_id) { new_wallet(balance: 10_000) }
  let(:payment) { Payments.pay_with_wallet(db, actor: "spec", key: SecureRandom.uuid, order_id:, wallet_id:) }

  before { LedgerLog.start_over(db, reason: "A spec began.") }

  # [entry's lines that are shown, each as {format => fields}] and how many are hidden.
  def read(**asked)
    receipt = service.get_receipt(v1::GetReceiptRequest.new(**asked), nil).receipt
    return if receipt.empty?

    JSON.parse(receipt).fetch("entries").map do |entry|
      shown = entry["parts"].filter_map { it["text"]&.lines(chomp: true) }
      { kind: shown.first[2], amounts: shown.drop(1).to_h { [it[5], it[6].to_i] }, hidden: entry["parts"].count { it["hash"] } }
    end
  end

  def refund(amount)
    Refunds.create(db, actor: "spec", key: SecureRandom.uuid, payment_id: payment.fetch("payment_id"), amount: usd(amount))
  end

  def seal
    journals = db[Ledger::JOURNALS].where(reference_type: %w[payments.payment payments.refund], reference_id: references)
    LedgerLog.seal(db, journals.select_map(:id))
  end

  def references
    [payment.fetch("payment_id")] + db[Refunds::TABLE].where(order_id:).select_map(:id)
  end

  it "shows a customer what they paid and got back, and nothing of what the shop keeps" do
    payment
    expect(read(order_id:, buyer_id: owner_of(wallet_id))).to be_nil # not sealed yet
    refund(2000)
    seal
    expect(read(order_id:, buyer_id: owner_of(wallet_id)))
      .to match([{ kind: "wallet_payment", amounts: { "available" => -5000 }, hidden: 2 },
                 { kind: "wallet_refund", amounts: { "available" => 2000 }, hidden: 1 }])
  end

  it "shows a shop what it got and what the fee was, and not whose wallet it came from" do
    payment
    seal
    amounts = { "pending" => 4805, "fee_revenue" => 195 }
    expect(read(order_id:, merchant_id:)).to eq([{ kind: "wallet_payment", amounts:, hidden: 1 }])
  end

  it "shows it to a guest whom the caller has checked" do
    payment
    seal
    expect(read(order_id:, guest: true).size).to eq(1)
    expect { read(order_id:) }.to raise_error(GRPC::InvalidArgument)
  end

  it "shows each side of a transfer its own line" do
    to = new_wallet
    sent = Wallet.transfer(db, actor: "spec", key: SecureRandom.uuid, from_wallet_id: wallet_id, to_wallet_id: to,
                               amount: usd(300))
    journal_id = sent.fetch("journal_id")
    LedgerLog.seal(db, [journal_id])
    expect(read(journal_id:, buyer_id: owner_of(wallet_id)).first).to include(amounts: { "available" => -300 }, hidden: 1)
    expect(read(journal_id:, buyer_id: owner_of(to)).first).to include(amounts: { "available" => 300 }, hidden: 1)
  end

  it "shows nobody else anything" do
    payment
    seal
    stranger = owner_of(new_wallet)
    journal_id = payment.fetch("journal_id")
    [{ order_id:, buyer_id: stranger }, { order_id:, merchant_id: new_merchant }, { journal_id:, buyer_id: stranger },
     { journal_id: "x", buyer_id: stranger }, { order_id: SecureRandom.uuid, guest: true }].each do |asked|
      expect { read(**asked) }.to raise_error(GRPC::NotFound)
    end
  end

  it "gives the newest checkpoint, and proof that it begins with an earlier one" do
    expect { service.get_ledger_log(v1::GetLedgerLogRequest.new, nil) }.to raise_error(GRPC::NotFound) if LedgerLog.head(db).nil?
    LedgerLog.start_over(db, reason: "A spec began.") # on a new database no log has ended yet
    payment
    seal
    refund(100)
    seal
    log = service.get_ledger_log(v1::GetLedgerLogRequest.new, nil)
    expect(log).to have_attributes(size: 2, checkpoint: start_with("#{log.origin}\n2\n"))
    expect(log.ended.first.reason).to eq("A spec began.")
    proof = service.get_ledger_log_proof(v1::GetLedgerLogProofRequest.new(origin: log.origin, earlier: 1, size: 2), nil)
    expect(proof.path.size).to eq(1)
    wrong = v1::GetLedgerLogProofRequest.new(origin: log.origin, earlier: 1, size: 99)
    expect { service.get_ledger_log_proof(wrong, nil) }.to raise_error(GRPC::InvalidArgument)
  end
end
