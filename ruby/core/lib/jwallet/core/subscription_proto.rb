# frozen_string_literal: true

module Jwallet
  module Core
    # Subscription rows to messages. Used by services with an @db.
    module SubscriptionProto
      private

      # A page at a time, so names, plans and overdue payments cost one query each.
      def subscriptions_proto(rows)
        plans = ::Subscriptions::Plans.by_id(@db, rows.flat_map { it.values_at(:plan_id, :next_plan_id) }.compact)
        open = ::Subscriptions.open_charges(@db, rows.map { it[:id] })
        emails = buyer_emails(rows)
        shops = shop_names(rows)
        left = ::Subscriptions.uses_left(@db, rows, plans)
        rows.map do |row|
          next_plan = row[:next_plan_id] && plan_proto(plans.fetch(row[:next_plan_id]))
          V1::Subscription.new(plan: plan_proto(plans.fetch(row[:plan_id])), next_plan:, merchant_name: shops[row[:merchant_id]],
                               buyer_email: emails[row[:buyer_id]], **facts(row), **overdue(row, open[row[:id]]),
                               **allowance(left[row[:id]]))
        end
      end

      def shop_names(rows) = @db[Merchants::TABLE].where(id: rows.map { it[:merchant_id] }.uniq).select_hash(:id, :name)

      def buyer_emails(rows)
        @db[BuyerAccounts::ACCOUNTS].where(buyer_id: rows.map { it[:buyer_id] }.uniq).select_hash(:buyer_id, :email)
      end

      def allowance(left) = left ? { uses_left: left[:left], more_at: timestamp(left[:more_at]) } : {}

      def uses_proto(rows)
        subs = @db[::Subscriptions::TABLE].where(id: rows.map { it[:subscription_id] }.uniq).as_hash(:id)
        plans = ::Subscriptions::Plans.by_id(@db, subs.values.map { it[:plan_id] })
        emails = buyer_emails(subs.values)
        rows.map do |row|
          sub = subs.fetch(row[:subscription_id])
          plan = plans.fetch(sub[:plan_id])
          V1::SubscriptionUse.new(buyer_email: emails[sub[:buyer_id]], plan_name: plan[:name], includes: plan[:includes],
                                  **use_facts(row))
        end
      end

      def use_facts(row)
        times = %i[used_at undone_at].to_h { [it, timestamp(row[it])] }
        { **row.slice(:id, :subscription_id, :used_by), **times, number: format("%04d", row[:id][-6..].hex % 10_000) }
      end

      def facts(row)
        times = %i[period_start period_end resumes_at canceled_at created_at].to_h { [it, timestamp(row[it])] }
        words = %i[id buyer_id status card_id stopped_by cancel_reason].to_h { [it, row[it].to_s] }
        { **times, **words, pay_with: row[:method], ends: row[:ends], pauses: row[:pauses] }
      end

      def overdue(row, charge)
        return {} unless charge

        { payment_under_way: row[:due_at].nil?, failure_code: charge[:failure_code].to_s,
          next_try_at: timestamp(charge[:next_try_at]), retry_until: timestamp(charge[:retry_until]) }
      end

      # The shop's own view, with who is on it.
      def own_plan(row, counts = ::Subscriptions::Plans.head_counts(@db, [row[:id]])[row[:id]])
        people = %w[ACTIVE TRIALING PAST_DUE PAUSED].to_h { [it.downcase.to_sym, counts.fetch(it, 0)] }
        plan_proto(row, **people)
      end

      def plan_proto(row, **)
        V1::SubscriptionPlan.new(**row.slice(:id, :code, :merchant_id, :name, :description, :period_unit, :period_count,
                                             :trial_days, :status, :switchable),
                                 **row.slice(:includes, :includes_count, :includes_every).compact,
                                 price: V1::Money.new(amount_minor: row[:amount], currency: row[:currency]),
                                 created_at: timestamp(row[:created_at]), **)
      end

      def charges_proto(rows)
        names = ::Subscriptions::Plans.by_id(@db, rows.filter_map { it[:plan_id] }).transform_values { it[:name] }
        rows.map { charge_proto(it, names[it[:plan_id]].to_s) }
      end

      def switch_proto(plan:, now:, later_at:)
        now &&= V1::SwitchNow.new(due_today: V1::Money.new(amount_minor: now.due_today, currency: plan[:currency]),
                                  credit: V1::Money.new(amount_minor: now.credit, currency: plan[:currency]),
                                  next_charge_at: timestamp(now.next_charge_at))
        V1::SubscriptionSwitch.new(plan: plan_proto(plan), now:, later_at: timestamp(later_at))
      end

      def charge_proto(row, plan_name)
        credit = V1::Money.new(amount_minor: row[:credit], currency: row[:currency])
        times = %i[period_start period_end paid_at].to_h { [it, timestamp(row[it])] }
        amount = V1::Money.new(amount_minor: row[:amount], currency: row[:currency])
        V1::SubscriptionCharge.new(**row.slice(:id, :order_id, :status, :tries), failure_code: row[:failure_code].to_s, amount:,
                                                                                 credit:, plan_name:,
                                                                                 **times)
      end

      def timestamp(time) = time && Google::Protobuf::Timestamp.new(seconds: time.to_i, nanos: time.nsec)
    end
  end
end
