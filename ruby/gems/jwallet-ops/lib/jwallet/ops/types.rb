# frozen_string_literal: true

module Jwallet
  module Ops
    # GraphQL types for the ops schema. Money is a BigInt of minor units in the
    # row's currency, never a float; the client formats it.
    module Types
      class BaseObject < GraphQL::Schema::Object; end

      Money = GraphQL::Types::BigInt
      Time = GraphQL::Types::ISO8601DateTime
      Json = GraphQL::Types::JSON

      class ReconStatus < GraphQL::Schema::Enum
        value "OPEN", value: "open"
        value "RESOLVED", value: "resolved"
        value "ALL", value: "all"
      end

      class ReconException < BaseObject
        description "One unexplained difference between our ledger and Stripe, kept until a person or recon resolves it."
        field :id, ID, null: false
        field :run_id, ID, null: false
        field :kind, String, null: false, description: "missing_internal, missing_external, mismatch or drift"
        field :source, String, description: "capture, refund, transfer or payout"
        field :reference, String, null: false
        field :internal_id, String
        field :stripe_id, String
        field :amount_minor, Money
        field :currency, String
        field :detail, Json
        field :owner, String, null: false
        field :opened_at, Time, null: false
        field :age_seconds, Int, null: false
        field :last_seen_at, Time
        field :resolved_at, Time
        field :resolution, String
        field :resolved_by, String
        field :note, String

        def age_seconds = ((object[:resolved_at] || context[:now]) - object[:opened_at]).to_i
      end

      class ReconKindTotal < BaseObject
        field :currency, String
        field :kind, String, null: false
        field :count, Int, null: false
        field :value_minor, Money, null: false
      end

      class ReconAgeBucket < BaseObject
        field :bucket, String, null: false, description: "lt_1d, d1_3, d3_7 or gt_7d"
        field :currency, String
        field :count, Int, null: false
        field :value_minor, Money, null: false
      end

      class ReconSummary < BaseObject
        field :by_kind, [ReconKindTotal], null: false
        field :by_age, [ReconAgeBucket], null: false
        field :oldest_opened_at, Time
      end

      class ReconRun < BaseObject
        field :id, ID, null: false
        field :run_type, String, null: false
        field :status, String, null: false
        field :window_start, Time
        field :window_end, Time
        field :created_at, Time, null: false
        field :finished_at, Time
        field :error, String
        field :stats, Json
      end

      class DisputeEvent < BaseObject
        field :id, ID, null: false
        field :kind, String, null: false
        field :from_status, String
        field :to_status, String
        field :actor, String
        field :stripe_event_id, String
        field :detail, Json
        field :created_at, Time, null: false
      end

      class DisputeMovement < BaseObject
        field :id, ID, null: false
        field :kind, String, null: false, description: "HOLD, WITHDRAWAL, FEE, REINSTATEMENT, HOLD_RELEASE or LOSS"
        field :amount_minor, Money, null: false, hash_key: :amount
        field :currency, String, null: false
        field :journal_id, ID
        field :hold_id, ID
        field :created_at, Time, null: false
      end

      class Dispute < BaseObject
        field :id, ID, null: false
        field :stripe_dispute_id, String, null: false
        field :stripe_charge_id, String
        field :stripe_payment_intent_id, String
        field :payment_id, ID
        field :merchant_id, ID
        field :merchant_name, String, description: "What the shop calls itself"
        field :amount_minor, Money, null: false, hash_key: :amount
        field :currency, String, null: false
        field :reason, String
        field :status, String, null: false
        field :disposition, String
        field :open, Boolean, null: false
        field :evidence, Json, description: "Only loaded by Query.dispute"
        field :evidence_submitted_at, Time
        field :evidence_due_by, Time
        field :opened_at, Time, null: false
        field :closed_at, Time
        field :updated_at, Time
        field :events, [DisputeEvent], null: false
        field :movements, [DisputeMovement], null: false

        def open = object[:closed_at].nil?
        def events = context[:queries].disputes.events(object[:id])
        def movements = context[:queries].disputes.movements(object[:id])
      end

      class LedgerAccount < BaseObject
        field :id, ID, null: false, hash_key: :account_id
        field :owner_type, String, null: false, description: "wallet, merchant or platform"
        field :owner_id, ID
        field :owner_name, String, description: "The shop's, when a shop owns it. Customers are not named here"
        field :purpose, String, null: false
      end

      class Posting < BaseObject
        field :id, ID, null: false
        field :amount_minor, Money, null: false, hash_key: :amount,
                                    description: "Signed: positive adds to the account balance, negative takes from it"
        field :currency, String, null: false
        field :account, LedgerAccount, null: false

        def account = object
      end

      class Journal < BaseObject
        field :id, ID, null: false
        field :kind, String, null: false
        field :reference_type, String, null: false
        field :reference_id, ID, null: false
        field :reverses_journal_id, ID
        field :created_at, Time, null: false
        field :balanced, Boolean, null: false, description: "Postings sum to zero in every currency"
        field :postings, [Posting], null: false
      end

      class Operator < BaseObject
        description "The signed-in member of staff"
        field :id, ID, null: false, method: :operator_id
        field :email, String, null: false
        field :name, String, null: false
        field :role, String, null: false, description: "VIEWER, OPERATOR or ADMIN"
      end

      class AuditEvent < BaseObject
        field :id, ID, null: false
        field :occurred_at, Time, null: false
        field :actor_type, String, null: false, description: "operator, buyer, merchant, service or anonymous"
        field :actor_id, String
        field :actor_name, String, description: "The member of staff, when it was one"
        field :action, String, null: false
        field :target, String
        field :ip, String
        field :details, Json
      end

      class StatusCheck < BaseObject
        field :name, String, null: false, description: "The part of jwallet, as on the status page"
        field :level, String, null: false, description: "What the page shows: OPERATIONAL, DEGRADED or OUTAGE"
        field :reading, String, null: false, description: "What the last check saw, which the page may not follow yet"
        field :causes, [String], null: false
        field :checked_at, Time, null: false
      end

      class CustomerKind < GraphQL::Schema::Enum
        Queries::Timeline::KINDS.each { value it.upcase, value: it }
      end

      class TimelineGroup < GraphQL::Schema::Enum
        Queries::Timeline::GROUPS.each { value it.upcase, value: it }
      end

      class TimelineEvent < BaseObject
        field :type, String, null: false, description: "order, wallet_payment, card_payment, topup, " \
                                                       "transfer_sent, transfer_received, refund, dispute, payout, " \
                                                       "identity_check, stopped or allowed"
        field :id, ID, null: false, description: "The record's own id. A stop and its undoing share one"
        field :at, Time, null: false
        field :amount_minor, Money, hash_key: :amount
        field :reward_minor, Money, hash_key: :reward, description: "What a shop's reward covered on top of the amount"
        field :currency, String
        field :status, String, description: "Where it stands now; the product, for stopped and allowed"
        field :reason, String
        field :note, String, description: "What staff wrote for each other"
        field :actor_name, String, description: "The member of staff who did it"
        field :order_id, ID
        field :order_reference, String
        field :merchant_id, ID, description: "The shop, on a buyer's timeline"
        field :merchant_name, String
        field :person_id, ID, description: "The other person in a transfer, or who paid, on a shop's timeline"
      end

      class Timeline < BaseObject
        field :events, [TimelineEvent], null: false
        field :next_cursor, String
      end

      class LedgerLookup < BaseObject
        field :query, String, null: false
        field :reference_type, String
        field :reference_id, ID, description: "Null when the query is not a UUID or type:UUID"
        field :journals, [Journal], null: false
      end
    end
  end
end
