# frozen_string_literal: true

module Jwallet
  module Demo
    # What Nadia did for two buyers: one who asked to have sending money paused
    # and got it back, and one still stopped when the visitor arrives.
    class SupportDesk
      # days_left: before the end of the story. lasted: in days, when it is over.
      CASES = [
        { days_left: 41, lasted: 2, reason: "customer_request", note: "Lost their phone on a train. Asked us to pause sending." },
        { days_left: 2, reason: "reported", note: "A shop had a call from someone using this name. Waiting to hear back." }
      ].freeze
      # The first buyers in the catalogue have stories of their own.
      REGULARS = Catalog.buyers.drop(12).select { it.tier == "VERIFIED" }.min_by(CASES.size, &:joins).freeze

      def initialize(builder, actions, script)
        @builder = builder
        @db = actions.db
        @actions = actions
        @script = script
      end

      def plan(day)
        CASES.zip(REGULARS).each do |plan, buyer|
          stop(plan, buyer, day) if day == @script.days - plan[:days_left] && buyer.joins < day
        end
      end

      private

      def stop(plan, buyer, day)
        @builder.later(day, 11, buyer.slug) do
          stopped = Identity.restrict(@db, actor: nadia, key: SecureRandom.uuid, buyer_id: @actions.id_of(buyer),
                                           product: "send_money", **plan.slice(:reason, :note))
          next unless plan[:lasted]

          @builder.later(day + plan[:lasted], 15, buyer.slug) do
            Identity.lift_restriction(@db, actor: nadia, restriction_id: stopped.fetch("restriction_id"))
          end
        end
      end

      def nadia = Door.operator_id(@db)
    end
  end
end
