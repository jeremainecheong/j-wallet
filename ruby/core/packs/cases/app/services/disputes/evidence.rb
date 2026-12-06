# frozen_string_literal: true

require "json"

module Disputes
  # The merchant's side of a case: draft evidence, its submission to Stripe
  # and acceptance. Calling Stripe is the workflow's job; these methods record
  # what was decided and what Stripe answered.
  class Evidence
    # Stripe's text evidence fields (file uploads are out of scope for now).
    FIELDS = %w[
      access_activity_log billing_address cancellation_policy_disclosure cancellation_rebuttal customer_email_address
      customer_name customer_purchase_ip duplicate_charge_explanation duplicate_charge_id product_description
      refund_policy_disclosure refund_refusal_explanation service_date shipping_address shipping_carrier shipping_date
      shipping_tracking_number uncategorized_text
    ].freeze
    MAX_LENGTH = 20_000
    OPERATION = "cases.dispute.evidence"

    def initialize(db)
      @db = db
    end

    def save(actor:, key:, dispute_id:, evidence:)
      evidence = validate!(evidence)
      Jwallet::Shared::Db.transaction(@db) do
        Idempotency.run(@db, actor:, operation: OPERATION, key:, params: { dispute_id:, evidence: }) do
          row = respondable!(dispute_id)
          @db[DISPUTES].where(id: row[:id]).update(evidence: Sequel.cast(JSON.generate(evidence), :jsonb),
                                                   updated_at: Sequel::CURRENT_TIMESTAMP)
          Disputes.add_event(@db, dispute_id: row[:id], kind: "evidence_saved", actor:, detail: { fields: evidence.keys.sort })
          { "dispute_id" => row[:id] }
        end
      end
      Disputes.get(@db, dispute_id)
    end

    def record_submission(dispute_id:, actor:, dispute:)
      Jwallet::Shared::Db.transaction(@db) do
        row = Disputes.find!(@db, dispute_id, lock: true)
        if row[:evidence_submitted_at].nil?
          @db[DISPUTES].where(id: row[:id]).update(evidence_submitted_at: Sequel::CURRENT_TIMESTAMP)
          Disputes.add_event(@db, dispute_id: row[:id], kind: "evidence_submitted", actor:)
        end
      end
      Disputes.apply_stripe_dispute(@db, dispute:, actor:)
    end

    def record_acceptance(dispute_id:, actor:, reason:, dispute:)
      Jwallet::Shared::Db.transaction(@db) do
        row = Disputes.find!(@db, dispute_id, lock: true)
        if row[:disposition].nil?
          @db[DISPUTES].where(id: row[:id]).update(disposition: "ACCEPTED")
          Disputes.add_event(@db, dispute_id: row[:id], kind: "accepted", actor:, detail: { reason: reason.to_s })
        end
      end
      Disputes.apply_stripe_dispute(@db, dispute:, actor:)
    end

    private

    def validate!(evidence)
      raise InvalidRequest, "evidence must be a map of field names to text" unless evidence.is_a?(Hash)

      evidence = evidence.to_h { |field, value| [field.to_s, value] }
      unknown = evidence.keys - FIELDS
      raise InvalidRequest, "unknown evidence fields: #{unknown.sort.join(', ')}" if unknown.any?

      evidence.each do |field, value|
        raise InvalidRequest, "#{field} must be text" unless value.is_a?(String)
        raise InvalidRequest, "#{field} is longer than #{MAX_LENGTH} characters" if value.length > MAX_LENGTH
      end
      evidence.reject { |_, value| value.strip.empty? }
    end

    def respondable!(dispute_id)
      row = Disputes.find!(@db, dispute_id, lock: true)
      raise InvalidState, "dispute #{dispute_id} is #{row[:status]}" unless RESPONDABLE_STATUSES.include?(row[:status])
      raise InvalidState, "evidence for dispute #{dispute_id} was already submitted" if row[:evidence_submitted_at]

      row
    end
  end
end
