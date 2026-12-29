# frozen_string_literal: true

module Jwallet
  module Ops
    module Queries
      # What the checks behind the public status page last found, for staff.
      class StatusChecks
        def initialize(db)
          @db = db
        end

        def list
          @db[Sequel[:status][:components]]
            .select(:name, :level, :reading, :checked_at, Sequel.function(:to_jsonb, :causes).as(:causes)).order(:name).all
        end
      end
    end
  end
end
