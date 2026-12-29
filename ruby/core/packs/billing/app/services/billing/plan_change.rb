# frozen_string_literal: true

module Billing
  # Works out what a move to another plan means in Stripe. It changes nothing:
  # the ChangePlan workflow carries it out and then reports the subscription
  # back, and SubscriptionSync takes effect from that.
  #
  #   checkout   no subscription yet: pay on Stripe's page
  #   upgrade    now, charging the difference for the rest of the period
  #   downgrade  a cheaper paid plan, from the next period
  #   cancel     to the free plan, when the paid period ends
  #   resume     stay on the current plan, dropping a scheduled change
  #   none       already there
  class PlanChange
    def initialize(db)
      @db = db
    end

    def call(account_id:, plan_code:)
      account = Accounts.find!(@db, account_id)
      target = Catalog.on_sale!(@db, plan_code)
      current = Catalog.find!(@db, account[:plan_id])
      # Staying on a plan keeps the version the customer bought.
      target = current if target["code"] == current["code"]
      { "kind" => kind(account, current, target), "account_id" => account_id, "plan" => stripe_plan(target),
        "current_plan" => stripe_plan(current), "has_pending_change" => !account[:pending_plan_id].nil?,
        "stripe_customer_id" => account[:stripe_customer_id], "stripe_subscription_id" => account[:stripe_subscription_id],
        "checkout_session_id" => account[:checkout_session_id], **contact(account_id) }
    end

    private

    def kind(account, current, target)
      if account[:stripe_subscription_id].nil?
        return Catalog.free?(target) ? "none" : "checkout"
      end
      return account[:pending_plan_id] ? "resume" : "none" if target == current
      return "cancel" if Catalog.free?(target)

      target["monthly_price"] > current["monthly_price"] ? "upgrade" : "downgrade"
    end

    def stripe_plan(plan)
      { **plan.slice("code", "version", "name", "monthly_price", "currency"),
        "lookup_key" => SubscriptionSync.lookup_key(plan["code"], plan["version"]) }
    end

    # Who Stripe addresses the invoices to.
    def contact(account_id)
      merchant_id = Accounts.merchant_ids(@db, account_id).first
      entity = @db[Onboarding::LEGAL_ENTITIES].where(merchant_id:).first
      { "name" => entity ? entity[:legal_name] : Merchants.find!(@db, merchant_id)[:name],
        "email" => entity && entity[:support_email] }
    end
  end
end
