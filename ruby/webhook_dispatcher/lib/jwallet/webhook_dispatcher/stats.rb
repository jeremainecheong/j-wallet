# frozen_string_literal: true

module Jwallet
  module WebhookDispatcher
    # Health by age, not just counts: how many deliveries are in each state,
    # and how long the oldest pending one has waited since its event.
    module Stats
      module_function

      def call(db)
        counts = db[Tables::DELIVERIES].group_and_count(:status).to_h { |r| [r[:status], r[:count]] }
        oldest = db[Tables::DELIVERIES].where(status: "PENDING").min(:created_at)
        {
          "counts" => counts,
          "oldest_pending_age_seconds" => oldest && (db.get(Sequel::CURRENT_TIMESTAMP) - oldest).round
        }
      end
    end
  end
end
