# frozen_string_literal: true

module Jwallet
  module Demo
    # Fern & Field's staff while someone watches: they work through the online
    # orders at a calm pace. A visitor who ordered something is served
    # quickly, unless they are behind the counter themselves.
    class Staff
      CALM = { "NEW" => 240, "PREPARING" => 200, "READY" => 260 }.freeze
      QUICK = { "NEW" => 20, "PREPARING" => 25, "READY" => 300 }.freeze
      AFTER = { "NEW" => "PREPARING", "PREPARING" => "READY", "READY" => "COLLECTED" }.freeze
      SINCE = { "NEW" => :paid_at, "PREPARING" => :started_at, "READY" => :ready_at }.freeze

      def initialize(takeaway, crowd_ids:)
        @takeaway = takeaway
        @crowd_ids = crowd_ids
        @opened = Time.now
        @ours = Set.new
      end

      # An order somebody in the crowd placed.
      def expect(id) = @ours << id

      def work(role:, now: Time.now)
        @takeaway.queue.each do |order|
          stage = order[:stage]
          visitors = visitors?(order)
          next if visitors && role != "buyer"
          next if now - (order[SINCE.fetch(stage)] || order[:created_at]) < (visitors ? QUICK : CALM).fetch(stage)
          next if stage == "NEW" && !visitors && too_early?(order, now)

          @takeaway.move(order[:id], AFTER.fetch(stage))
        end
      end

      private

      def visitors?(order) = order[:created_at] > @opened && !@ours.include?(order[:id]) && !@crowd_ids.include?(order[:buyer_id])
      def too_early?(order, now) = !order[:asap] && order[:pickup_at] > now + (order[:prep_minutes] * 60)
    end
  end
end
