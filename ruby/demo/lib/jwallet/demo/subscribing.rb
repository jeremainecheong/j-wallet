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

      # The ways one can change its plan now: {plan:, now:, later_at:}, cheapest first.
      def ways_to_switch(id) = Subscriptions.switches(db, Subscriptions.find!(db, id), now: right_now)

      # at: "NOW" or "PERIOD_END".
      def switch_plan(buyer, id, plan_id, at:, due_today: 0)
        moved = Subscriptions.switch(db, now: right_now, actor: Actions::ACTOR, key:, id:, buyer_id: id_of(buyer), plan_id:, at:,
                                         due_today:)
        moved["attempt"]&.then { charge(it) }
      end

      # Subscriptions of these people with something left to use now, such as today's newspaper.
      # Whoever has not joined jwallet yet has none.
      def ready_to_use(people)
        known = people.filter_map { world.buyers[it.slug]&.fetch("buyer_id") }
        rows = db[Subscriptions::TABLE].where(status: %w[TRIALING ACTIVE], buyer_id: known).all
        left = Subscriptions.uses_left(db, rows, Subscriptions::Plans.by_id(db, rows.map { it[:plan_id] }), now: right_now)
        rows.select { left.dig(it[:id], :left).to_i.positive? }.map { it[:id] }
      end

      # ago: seconds, so that not everybody comes in at the same moment.
      def use_pass(id, ago: 0) = Subscriptions.use(db, id:, by: "BUYER", actor: Actions::ACTOR, key:, now: right_now - ago)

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
