# frozen_string_literal: true

require_relative "spec_helper"
require_relative "../lib/jwallet/orchestrator/activities/refund_sweep"

RSpec.describe Jwallet::Orchestrator::Activities::ListPendingCardRefunds, :db do
  subject(:activity) { described_class.new(db:) }

  let(:db) { Jwallet::Orchestrator.db }

  def insert((schema, table), row) = db[Sequel[schema][table]].insert(row)

  def journal(reference_id)
    db[Sequel[:ledger][:journals]].returning(:id).insert(kind: "spec", reference_type: "spec", reference_id:).first[:id]
  end

  # A captured card payment as the card capture flow records it, without the
  # ledger postings (the sweeper never reads them). Returns [payment_id, order_id].
  def card_payment
    merchant_id, order_id, attempt_id, payment_id = Array.new(4) { SecureRandom.uuid }
    insert(%i[onboarding merchants], id: merchant_id, name: "Spec")
    insert(%i[orders orders], id: order_id, merchant_id:, intent: "CAPTURE", amount: 500, currency: "USD")
    insert(%i[payments payment_attempts], id: attempt_id, order_id:, capture_method: "automatic", amount: 500,
                                          currency: "USD", stripe_payment_method_id: "pm", status: "CAPTURED")
    insert(%i[payments payments], id: payment_id, order_id:, method: "CARD", amount: 500, fee: 0, currency: "USD",
                                  status: "SUCCEEDED", journal_id: journal(payment_id), payment_attempt_id: attempt_id,
                                  stripe_payment_intent_id: "pi_#{attempt_id}")
    [payment_id, order_id]
  end

  def card_refund(status:, age_seconds:)
    refund_id = SecureRandom.uuid
    db.transaction do
      payment_id, order_id = card_payment
      insert(%i[payments refunds], id: refund_id, payment_id:, order_id:, amount: 200, currency: "USD", status:,
                                   journal_id: journal(refund_id),
                                   created_at: Sequel.lit("now() - ?::INTERVAL", "#{age_seconds} seconds"),
                                   completed_at: status == "PENDING" ? nil : Sequel::CURRENT_TIMESTAMP)
    end
    refund_id
  end

  it "lists card refunds pending longer than the minimum age, as RefundWorkflow inputs" do
    stalled = card_refund(status: "PENDING", age_seconds: 600)
    fresh = card_refund(status: "PENDING", age_seconds: 10)
    done = card_refund(status: "SUCCEEDED", age_seconds: 600)
    ancient = card_refund(status: "PENDING", age_seconds: 40 * 24 * 3600)

    listed = activity.execute({ "min_age_seconds" => 300 })
    ids = listed.map { |refund| refund["refund_id"] }

    expect(ids).to include(stalled)
    expect(ids).not_to include(fresh, done, ancient)
    expect(listed.find { |refund| refund["refund_id"] == stalled })
      .to include("amount_minor" => 200, "currency" => "USD", "payment_intent_id" => start_with("pi_"))
  end
end
