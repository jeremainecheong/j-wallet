# frozen_string_literal: true

module Jwallet
  module Ops
    module Queries
      # Disputes as the dispute workflow records them in the cases schema.
      class Disputes
        OPEN_STATUSES = %w[WARNING_NEEDS_RESPONSE WARNING_UNDER_REVIEW NEEDS_RESPONSE UNDER_REVIEW].freeze
        MAX_LIMIT = 500

        COLUMNS = %i[id stripe_dispute_id stripe_charge_id stripe_payment_intent_id payment_id merchant_id amount
                     currency reason status disposition evidence_submitted_at evidence_due_by opened_at closed_at
                     updated_at].map { Sequel[:disputes][it] }.freeze

        def initialize(db)
          @db = db
        end

        # What a shop calls itself, for a dispute already matched to one.
        SHOP_NAME = Sequel[:shops][:name].as(:merchant_name)

        # Open disputes first, soonest evidence deadline first; then closed
        # ones, newest first.
        def list(statuses: nil, merchant_id: nil, limit: 100)
          ds = disputes.select(*COLUMNS, SHOP_NAME)
          ds = ds.where(status: statuses) if statuses&.any?
          ds = ds.where(merchant_id:) if merchant_id
          ds.order(Sequel.lit("closed_at IS NOT NULL"), Sequel.asc(:evidence_due_by, nulls: :last),
                   Sequel.desc(:opened_at))
            .limit(limit.clamp(1, MAX_LIMIT)).all
        end

        def find(id)
          return nil unless Uuid.valid?(id)

          disputes.select(*COLUMNS, SHOP_NAME, :evidence).where(Sequel[:disputes][:id] => id).first
        end

        def events(dispute_id)
          @db[Sequel[:cases][:dispute_events]]
            .select(:id, :kind, :from_status, :to_status, :actor, :stripe_event_id, :detail, :created_at)
            .where(dispute_id:).order(:created_at, :id).all
        end

        def movements(dispute_id)
          @db[Sequel[:cases][:dispute_movements]]
            .select(:id, :kind, :amount, :currency, :journal_id, :hold_id, :created_at)
            .where(dispute_id:).order(:created_at, :id).all
        end

        private

        def disputes
          @db.from(Sequel[:cases][:disputes].as(:disputes))
             .left_join(Sequel[:onboarding][:shop_names].as(:shops), id: Sequel[:disputes][:merchant_id])
        end
      end
    end
  end
end
