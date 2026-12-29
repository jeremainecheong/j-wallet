# frozen_string_literal: true

module Jwallet
  module Demo
    # The part of Actions that deals with what renews by itself. The moment of
    # the story goes in as now, since a subscription keeps its own calendar.
    module Subscribing
      BATCH = 200

      # Returns the plan's id.
      def offer_plan(shop, **terms)
        Subscriptions::Plans.create(db, actor: Actions::ACTOR, key:, merchant_id: world.shop(shop).fetch("merchant_id"),
                                        currency: Actions::CURRENCY, **terms).fetch(:id)
      end

      # by: "WALLET" or "CARD". backed: a card steps in when the balance is too low. Returns the subscription's id.
      def subscribe(buyer, plan_id, by:, backed: false)
        buyer_id = id_of(buyer)
        due_today = Subscriptions.offer(db, code: db[Subscriptions::PLANS].where(id: plan_id).get(:code), buyer_id:)[:due_today]
        card_id = SavedPaymentMethods.list(db, buyer_id:).first.fetch("id") if backed || by == "CARD"
        joined = Subscriptions.join(db, now: right_now, actor: Actions::ACTOR, key:, plan_id:, buyer_id:, method: by, card_id:,
                                        due_today:)
        joined["attempt"]&.then { charge(it) }
        joined.fetch("subscription_id")
      end

      def leave(id) = Subscriptions.cancel(db, id:, by: "BUYER", now: right_now)
      def take_a_break(id, months) = Subscriptions.pause(db, id:, by: "BUYER", months:, now: right_now)

      # What the schedule does every minute: renew, remind, try again.
      def renew_subscriptions
        nil until renew_some < BATCH
      end

      private

      # Returns how many were due.
      def renew_some
        done = Subscriptions.run(db, now: right_now, limit: BATCH)
        raise done[:set_aside].values.first if done[:set_aside].any?

        done[:attempts].each { charge(it) }
        done[:due]
      end

      def right_now = Timeline.moment || Time.now
    end
  end
end
