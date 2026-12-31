# frozen_string_literal: true

module Reports
  # Where the figures of one report come from, and what the shop's clock says.
  # Both kinds make spans that answer the same questions with the same rows.
  class Source
    # Yields ClickHouse when it can answer, and the ledger with its stored days
    # otherwise. The block may run twice, so it must only read.
    def self.open(db, merchant_id)
      state = nil
      found = Analytics.answer(db, merchant_id) do |snapshot|
        yield new(db, merchant_id, state ||= Rollup.state(db, merchant_id), snapshot)
      end
      found || yield(new(db, merchant_id, up_to_date(db, merchant_id)))
    end

    # Brings the shop's stored days up to date if that is quick, and says how far they got.
    def self.up_to_date(db, merchant_id)
      Rollup.new(db, merchant_id, read: true).call(seconds: READER_SECONDS)
      Rollup.state(db, merchant_id)
    end
    private_class_method :up_to_date

    attr_reader :state

    def initialize(db, merchant_id, state, snapshot = nil)
      @db = db
      @merchant_id = merchant_id
      @state = state
      @snapshot = snapshot
    end

    # cut_at ends the last day early, see Span.
    def span(from:, to:, cut_at: nil, **)
      return Span.new(@db, merchant_id: @merchant_id, state:, from:, to:, cut_at:, **) unless @snapshot

      zone = state[:time_zone]
      starts, ends = [from, to + 1].map { Rollup.starts(@db, it, zone) }
      Analytics::Span.new(@snapshot, zone:, from:, to:, starts:, ends: cut_at || ends, **)
    end

    def today = state[:today]

    # Whether every question is answered as of the same moment.
    def still? = !@snapshot.nil?
  end
end
