# frozen_string_literal: true

module Jwallet
  module Demo
    # One payment on its way through every part of jwallet, for /engineering. The parts say themselves when they had it: these
    # are the OpenTelemetry spans of its trace. What has no span (the stream out of the database, the seal, Stripe calling
    # back) is read from the rows it left behind.
    class Trip
      # What an order here costs: small, so that a day of visitors changes little.
      ITEM = ["Poppy seeds", 450].freeze
      WAYS = %w[card balance].freeze
      # Everything has usually happened within three seconds. After this long it is shown as it is.
      LONGEST = 12
      MOST_SPANS = 200
      LAST_WORDS = 0.6
      # The marks a finished payment has left (Marks).
      NEEDED = %w[booked sealed stripe told mailed].freeze

      attr_reader :id, :way, :order_id, :started

      def initialize(way:, order_id:, clock: -> { Time.now })
        @id = SecureRandom.hex(16)
        @first_span = SecureRandom.hex(8)
        @way = way
        @order_id = order_id
        @clock = clock
        @started = clock.call
        @spans = {}
        @marks = []
        @lock = Mutex.new
      end

      # For whoever sends the payment off: what to pay, in a trace that is being kept, so every service it meets records its part.
      def ticket = { id:, order_id:, traceparent: "00-#{@id}-#{@first_span}-01", amount: ITEM.last }

      def add(spans) = @lock.synchronize { spans.each { |span| @spans[span[:id]] ||= span if @spans.size < MOST_SPANS } }

      def spans = @lock.synchronize { @spans.values }.sort_by { it[:from] }

      def over? = @over || false
      # Every part has had it, so it is worth showing to somebody else.
      def arrived? = over? && !@finished.nil?

      # Reads what the rows say, until there is nothing left to wait for. Services send their spans a moment after the fact,
      # so they get that moment.
      def look_again(db)
        return if over?

        now = @clock.call
        @marks = Marks.new(db, order_id:).to_a
        @finished ||= now if complete?
        @over = (@finished && now - @finished >= LAST_WORDS) || now - @started > LONGEST
      end

      # Times are milliseconds since the first thing that happened.
      def to_h
        all = spans
        zero = all.first&.fetch(:from) || micros(@started)
        since = ->(at) { ((at - zero) / 1000.0).round(2) }
        { id:, way:, order_id:, item: ITEM.first, amount: ITEM.last, at: @started.to_i, over: over?,
          spans: all.map { |span| span.except(:id).merge(from: since.call(span[:from]), to: since.call(span[:to])) },
          marks: @marks.map { |mark| mark.merge(at: since.call(micros(mark[:at]))) }.sort_by { it[:at] } }
      end

      private

      def micros(time) = (time.to_r * 1_000_000).to_i

      # It is in the books and sealed, the shop's server has heard and the receipt is queued. With a card, Stripe has called too.
      def complete? = (NEEDED - [("stripe" if way == "balance")] - @marks.map { it[:kind] }).empty?

      # What the database knows about it.
      class Marks
        def initialize(db, order_id:)
          @db = db
          @order_id = order_id
        end

        def to_a
          payment = @db[Payments::TABLE].where(order_id: @order_id, status: "SUCCEEDED").exclude(method: "REWARD")
                                        .select(:journal_id, :stripe_payment_intent_id, :created_at).first or return []
          [booked(payment), *sealed(payment[:journal_id]), *stripe(payment[:stripe_payment_intent_id]),
           *told(payment[:created_at]), *mailed]
        end

        private

        def booked(payment)
          { kind: "booked", at: payment[:created_at],
            lines: @db[Sequel[:ledger][:postings]].where(journal_id: payment[:journal_id]).order(:amount).select_map(:amount) }
        end

        # The first signature over a log that has this entry in it.
        def sealed(journal_id)
          entry = @db[Sequel[:ledger_log][:entries]].where(journal_id:).reverse(:log_id).select(:log_id, :idx).first or return []
          seal = @db[Sequel[:ledger_log][:checkpoints]].where(log_id: entry[:log_id]).where { size > entry[:idx] }
                                                       .order(:size).select(:size, :sealed_at).first or return []
          [{ kind: "sealed", at: seal[:sealed_at], entry: entry[:idx] + 1 }]
        end

        def stripe(intent)
          return [] unless intent

          @db[Sequel[:integration][:stripe_events]].where(object_id: intent, type: "payment_intent.succeeded")
                                                   .select_map(:received_at).map { { kind: "stripe", at: it } }
        end

        # The shop's server has answered.
        def told(since)
          shop = @db[Sequel[:orders][:orders]].where(id: @order_id).select(:merchant_id)
          endpoints = @db[Sequel[:integration][:merchant_webhook_endpoints]].where(merchant_id: shop).select_map(:id)
          @db[Sequel[:integration][:merchant_webhook_deliveries]]
            .where(endpoint_id: endpoints, event_type: "order.completed", status: "SUCCEEDED").where { created_at >= since }
            .where(Sequel.like(:body, "%#{@order_id}%")).select(:delivered_at, :last_response_status).limit(1)
            .map { { kind: "told", at: it[:delivered_at], status: it[:last_response_status] } }
        end

        def mailed
          @db[Sequel[:integration][:emails]].where(dedupe_key: "receipt/#{@order_id}").select_map(:created_at)
                                            .map { { kind: "mailed", at: it } }
        end
      end
    end
  end
end
