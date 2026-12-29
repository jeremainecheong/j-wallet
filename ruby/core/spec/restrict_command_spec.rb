# frozen_string_literal: true

require "jwallet/core/restrict_command"

RSpec.describe Jwallet::Core::RestrictCommand, :db do
  let(:command) { described_class.new(db) }
  let(:email) { "ops-#{SecureRandom.hex(6)}@example.com" }
  let!(:operator_id) { Operators.create(db, email:, name: "Spec Operator", role: "OPERATOR", actor: "spec").fetch("operator_id") }

  def audited(target) = db[Audit::EVENTS].where(target:).order(:occurred_at).select_map(%i[action actor_type actor_id])

  it "pauses a shop's payments until it is lifted, and records who did both" do
    merchant_id = new_merchant
    line = command.call("stop", "merchant", merchant_id, "accept_payments", "card_testing", email).first
    id = line[/restriction (\S+)\)/, 1]

    expect { new_order(merchant_id, 1000) }.to raise_error(Onboarding::NotEligible, /card_testing/)
    expect(command.call("list", "merchant", merchant_id)).to contain_exactly(/accept_payments\tcard_testing\t#{operator_id}/)

    expect(command.call("lift", "merchant", id, email)).to eq(["accept_payments allowed again (restriction #{id})"])
    command.call("lift", "merchant", id, email)
    expect { new_order(merchant_id, 1000) }.not_to raise_error
    expect(audited("merchant:#{merchant_id}"))
      .to eq([["merchant.restricted", "operator", operator_id], ["merchant.restriction_lifted", "operator", operator_id]])
  end

  it "stops a buyer sending money until it is lifted, and records who did both" do
    buyer_id = SecureRandom.uuid
    id = command.call("stop", "buyer", buyer_id, "send_money", "stolen_card", email).first[/restriction (\S+)\)/, 1]
    expect(Identity.policy(db, buyer_id).restricted?("send_money")).to be(true)

    command.call("lift", "buyer", id, email)
    expect(command.call("list", "buyer", buyer_id)).to eq(["nothing is stopped"])
    expect(audited("buyer:#{buyer_id}"))
      .to eq([["buyer.restricted", "operator", operator_id], ["buyer.restriction_lifted", "operator", operator_id]])
  end

  it "changes nothing for someone who is not an active operator" do
    Operators.disable(db, email:, actor: "spec")
    buyer_id = SecureRandom.uuid
    expect { command.call("stop", "buyer", buyer_id, "top_up", "r", email) }
      .to raise_error(described_class::Refused, /not an active operator/)
    expect(command.call("list", "buyer", buyer_id)).to eq(["nothing is stopped"])
  end

  it "says what to correct" do
    id = SecureRandom.uuid
    { [] => %r{bin/restrict stop}, ["stop", "shop", id, "top_up", "r", email] => %r{bin/restrict stop},
      ["stop", "buyer", id, "receive_payouts", "r", email] => /unknown product/,
      ["stop", "merchant", id, "accept_payments", "r", email] => /not found/,
      ["lift", "buyer", id, email] => /not found/, %w[list buyer nope] => /not a UUID/ }.each do |args, message|
      expect { command.call(*args) }.to raise_error(described_class::Refused, message)
    end
  end
end
