# frozen_string_literal: true

module Jwallet
  module Ops
    module Queries
      # Reconciliation exceptions written by the Python recon worker. An
      # exception is open until resolved_at is set; recon never auto-corrects
      # money, so each one has an owner and an age.
      class ReconExceptions
        STATUSES = %w[open resolved all].freeze
        MAX_LIMIT = 500
        AGE_BUCKETS = [
          ["lt_1d", "1 day"],
          ["d1_3", "3 days"],
          ["d3_7", "7 days"]
        ].freeze
        LAST_BUCKET = "gt_7d"
        BUCKET_ORDER = [*AGE_BUCKETS.map(&:first), LAST_BUCKET].freeze

        COLUMNS = %i[id run_id kind source reference internal_id stripe_id amount_minor currency detail owner
                     opened_at last_seen_at resolved_at resolution resolved_by note].freeze

        def initialize(db)
          @db = db
        end

        def list(status: "open", kind: nil, owner: nil, currency: nil, limit: 100)
          raise ArgumentError, "status must be one of #{STATUSES.join(', ')}" unless STATUSES.include?(status)

          ds = exceptions.select(*COLUMNS)
          ds = ds.where(resolved_at: nil) if status == "open"
          ds = ds.exclude(resolved_at: nil) if status == "resolved"
          ds = ds.where(kind:) if kind
          ds = ds.where(owner:) if owner
          ds = ds.where(currency:) if currency
          ds.order(:opened_at, :id).limit(limit.clamp(1, MAX_LIMIT)).all
        end

        # Open exceptions grouped by currency and kind, and by age bucket.
        # Value is the sum of absolute amounts in minor units: a missing
        # refund and a missing capture both count as money not explained. A
        # ledger that does not add up has no currency or amount of its own.
        def summary
          open = exceptions.where(resolved_at: nil)
          by_age = @db.from(open.select(age_bucket.as(:bucket), :currency, :amount_minor).as(:aged))
                      .group_and_count(:bucket, :currency).select_append(value_sum)

          {
            by_kind: open.group_and_count(:currency, :kind).select_append(value_sum).order(:currency, :kind).all,
            by_age: by_age.all.sort_by { |row| [BUCKET_ORDER.index(row[:bucket]), row[:currency].to_s] },
            oldest_opened_at: open.min(:opened_at)
          }
        end

        def runs(limit: 20)
          @db[Sequel[:recon][:runs]]
            .select(:id, :run_type, :status, :window_start, :window_end, :created_at, :finished_at, :error, :stats)
            .order(Sequel.desc(:created_at)).limit(limit.clamp(1, 100)).all
        end

        private

        def exceptions = @db[Sequel[:recon][:exceptions]]

        def value_sum
          Sequel.function(:coalesce, Sequel.function(:sum, Sequel.function(:abs, :amount_minor)), 0).as(:value_minor)
        end

        def age_bucket
          cases = AGE_BUCKETS.to_h do |name, interval|
            [Sequel.lit("opened_at > now() - ?::INTERVAL", interval), name]
          end
          Sequel.case(cases, LAST_BUCKET)
        end
      end
    end
  end
end
