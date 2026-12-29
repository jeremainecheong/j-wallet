# frozen_string_literal: true

module Jwallet
  module Demo
    # What follows a sale in the days after it: work finished and captured,
    # refunds, and card disputes with their evidence and outcome.
    class AfterSale
      EVIDENCE = {
        "product_description" => "Ordered on the website and packed by hand the same day.",
        "shipping_carrier" => "Harbour Post", "shipping_tracking_number" => "HP 4471 0926 118",
        "uncategorized_text" => "The parcel was signed for at the buyer's address two days after the order."
      }.freeze

      BANK_DECIDES = 13 # days after it was opened

      def initialize(builder, actions, rng, last_day:)
        @builder = builder
        @actions = actions
        @rng = rng
        @last_day = last_day
      end

      def follow(sale, event, day)
        return unless sale
        return finish_work(sale, day) if sale.status == "AUTHORIZED"
        return unless %w[CAPTURED COMPLETED].include?(sale.status)

        case event.twist
        when "refunded" then refund(sale, day + @rng.rand(1..6))
        when "disputed" then by_chance(sale, day + @rng.rand(6..20))
        else remember(sale, event, day)
        end
      end

      def dispute(sale, day, reason:, ending:)
        lane = sale.shop.slug
        @builder.later(day, 9, lane) do
          opened = @actions.dispute(sale, reason)
          case ending
          when "accepted" then @builder.later(day + 1, 10, lane) { @actions.accept_dispute(opened) }
          when "won", "lost" then answer(opened, day, ending, lane)
          when "drafted" then @builder.later(day + 1, 10, lane) { @actions.draft_evidence(opened, EVIDENCE) }
          when "in_review" then @builder.later(day + 2, 10, lane) { @actions.answer_dispute(opened, EVIDENCE) }
          end
        end
      end

      private

      # The shop gives in to those a bank would still be deciding when the visitor arrives. Builder::OPEN_CASES are the
      # open ones: a shop with more than two cannot have an instant payout.
      def by_chance(sale, day)
        reason = Builder::DISPUTE_REASONS.sample(random: @rng)
        ending = %w[won won lost accepted].sample(random: @rng)
        return if day >= @last_day - 1

        dispute(sale, day, reason:, ending: day + BANK_DECIDES >= @last_day ? "accepted" : ending)
      end

      # A later dispute picks from these. Its evidence speaks of a parcel, so nothing sold at the shop.
      def remember(sale, event, day)
        return if sale.paid_by != "card" || [Script::CounterSale, Script::OrderAhead].include?(event.class)

        @builder.sales[sale.shop.slug] << [day, sale]
      end

      def finish_work(sale, day)
        done = day + @rng.rand(1..4)
        if @rng.rand < 0.1
          @builder.later(done, 12, sale.shop.slug) { @actions.cancel(sale) }
        else
          @builder.later(done, 15, sale.shop.slug) { @actions.capture(sale) }
        end
      end

      def refund(sale, day)
        amount = @rng.rand < 0.65 ? sale.amount : (sale.amount * [0.25, 0.5].sample(random: @rng)).to_i
        reason = Builder::REFUND_REASONS.sample(random: @rng)
        @builder.later(day, 11, sale.shop.slug) { @actions.refund(sale, amount, reason) }
      end

      def answer(opened, day, outcome, lane)
        @builder.later(day + 2, 14, lane) { @actions.answer_dispute(opened, EVIDENCE) }
        @builder.later(day + BANK_DECIDES, 16, lane) { @actions.decide_dispute(opened, outcome) }
      end
    end
  end
end
