# frozen_string_literal: true

module Subscriptions
  # A shop's subscribers. The shop sees who they are: joining says so.
  class Listing
    # What a person means by each, more or less.
    STATUSES = %w[TRIALING ACTIVE PAST_DUE PAUSED CANCELED].freeze

    def initialize(db)
      @db = db
    end

    def page(merchant_id:, limit: 20, starting_after: nil, status: nil, plan_id: nil)
      limit = 20 if limit.to_i.zero?
      raise InvalidRequest, "limit must be between 1 and 100" unless limit.between?(1, 100)

      scope = filtered(Merchants.find!(@db, merchant_id)[:id], status, plan_id)
      unless starting_after.to_s.empty?
        cursor = Subscriptions.find_for!(@db, starting_after, merchant_id:)
        scope = scope.where(Sequel.lit("(created_at, id) < (?, ?)", cursor[:created_at], cursor[:id]))
      end
      rows = scope.reverse(:created_at, :id).limit(limit + 1).all
      [rows.first(limit), rows.length > limit]
    end

    private

    def filtered(merchant_id, status, plan_id)
      scope = @db[TABLE].where(merchant_id:).exclude(status: "JOINING")
                        .where(Sequel.lit("cancel_reason IS DISTINCT FROM 'first_payment_failed'"))
      unless status.to_s.empty?
        raise InvalidRequest, "status must be one of #{STATUSES.join(', ')}" unless STATUSES.include?(status)

        scope = scope.where(status:)
      end
      return scope if plan_id.to_s.empty?

      scope.where(plan_id: Plans.find!(@db, merchant_id:, id: plan_id)[:id])
    end
  end
end
