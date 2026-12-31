# frozen_string_literal: true

module Jwallet
  module Ops
    module Queries
      # What the fraud checks stopped or kept back, for the people who decide
      # about it. Customers appear by id only.
      class Risk
        REVIEWS = Sequel[:risk][:reviews]
        CHECKS = Sequel[:risk][:assessments]
        FINDINGS = Sequel[:risk][:findings]
        # WAITING is a card not charged yet: nothing to decide so far.
        VIEWS = { "OPEN" => %w[OPEN], "SETTLED" => %w[APPROVED DECLINED CLOSED] }.freeze
        MAX_LIMIT = 200
        EARLIER = 25
        CHECK_COLUMNS = %i[id operation action enforced degraded score reasons amount currency buyer_id merchant_id order_id
                           outcome created_at].freeze

        def initialize(db)
          @db = db
        end

        # How much waits, and what the checks did since yesterday. What they
        # only watched went through, whatever they thought of it.
        def summary
          open = @db[REVIEWS].where(status: "OPEN")
          day = @db[CHECKS].where { created_at > Sequel.lit("now() - INTERVAL '1 day'") }
          { waiting: open.count, oldest_waiting_at: open.min(:created_at),
            checked: day.count, held: day.where(action: "HOLD", enforced: true).count,
            stopped: day.where(action: "BLOCK", enforced: true).count,
            degraded: day.where(degraded: true).count }
        end

        # Open ones by when they came, the longest wait first; settled ones
        # newest first.
        def reviews(view: "OPEN", limit: 100)
          rows = named(@db.from(REVIEWS.as(:r))).where(Sequel[:r][:status] => VIEWS.fetch(view))
          rows = view == "OPEN" ? rows.order(Sequel[:r][:created_at]) : rows.reverse(Sequel[:r][:decided_at])
          rows.limit(limit.clamp(1, MAX_LIMIT)).all
        end

        def review(id)
          Uuid.valid?(id) ? named(@db.from(REVIEWS.as(:r))).where(Sequel[:r][:id] => id).first : nil
        end

        # The facts it was decided on, and which of them can go on a list.
        def check(id)
          @db[CHECKS].where(id:).select(:signals, :degraded, Sequel.~(card_key: nil).as(:has_card),
                                        Sequel.~(device_key: nil).as(:has_device)).first
        end

        # What the same customer did before, or for a payout what the shop sold.
        def earlier(review)
          who = review[:operation] == "payout" ? { merchant_id: review[:merchant_id] } : { buyer_id: review[:buyer_id] }
          return [] if who.values == [nil]

          @db[CHECKS].where(who).exclude(id: review[:assessment_id]).where(Sequel[:created_at] <= review[:created_at])
                     .reverse(:created_at).limit(EARLIER).select(*CHECK_COLUMNS).all
        end

        # What was seen across everybody's payments: all that checks still heed, and the last day.
        def findings
          @db[FINDINGS].where { (expires_at > Sequel.function(:now)) | (seen_at > Sequel.lit("now() - INTERVAL '1 day'")) }
                       .reverse(:seen_at).limit(MAX_LIMIT).all
        end

        def entries
          @db[Sequel[:risk][:entries]].where(removed_at: nil, merchant_id: nil).reverse(:created_at).limit(MAX_LIMIT)
                                      .select(:id, :kind, :value, :treatment, :note, :created_by, :created_at).all
        end

        def rules
          @db[Sequel[:risk][:rules]].where(removed_at: nil).order(:created_at)
                                    .select(:id, :name, :operation, :conditions, :action, :created_by, :created_at).all
        end

        private

        def named(rows)
          rows.left_join(Sequel[:onboarding][:shop_names].as(:shops), id: Sequel[:r][:merchant_id])
              .select_all(:r).select_append(Sequel[:shops][:name].as(:merchant_name))
        end
      end
    end
  end
end
