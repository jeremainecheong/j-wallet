# frozen_string_literal: true

# Plans, a merchant's billing account and its invoices as REST resources.
# Rates are in basis points plus a fixed amount in minor units.
module BillingPresenter
  module_function

  def plan(plan)
    { "object" => "plan", "id" => plan.code, "name" => plan.name, "description" => plan.description,
      "price" => money(plan.monthly_price), "included_payments" => optional(plan, :included_payments),
      "overage_price" => money(plan.overage_price), "rates" => rates(plan.rates),
      "limits" => plan.limits.to_h.transform_keys(&:to_s) }
  end

  def call(billing)
    { "object" => "billing", "id" => billing.account_id, "plan" => plan(billing.plan),
      "pending_plan" => billing.pending_plan && plan(billing.pending_plan), "status" => billing.status.presence || "free",
      "current_period_start" => time(billing.current_period_start), "current_period_end" => time(billing.current_period_end),
      "rates" => rates(billing.rates), "custom_rates" => billing.custom_rates, "card" => card(billing.card),
      "has_portal" => billing.has_customer, "usage" => usage(billing.usage), "limits" => billing.limits.map { limit(it) } }
  end

  def invoice(invoice)
    { "object" => "invoice", "id" => invoice.id, "number" => invoice.number.presence, "status" => invoice.status,
      "description" => invoice.description, "amount_due" => money(invoice.amount_due),
      "amount_paid" => money(invoice.amount_paid), "url" => invoice.hosted_url.presence, "pdf_url" => invoice.pdf_url.presence,
      "issued_at" => time(invoice.issued_at), "paid_at" => time(invoice.paid_at),
      "next_attempt_at" => time(invoice.next_attempt_at) }
  end

  def usage(usage)
    { "from" => time(usage.from), "to" => time(usage.to), "payments" => usage.payments, "volume" => money(usage.volume),
      "fees" => money(usage.fees), "included_payments" => optional(usage, :included_payments),
      "overage_payments" => usage.overage_payments, "overage_amount" => money(usage.overage_amount),
      "days" => usage.days.map { { "date" => it.day, "payments" => it.payments, "volume_minor" => it.volume_minor } } }
  end

  def rates(rates)
    { "card" => { "bps" => rates.card_fee_bps, "fixed" => rates.card_fee_fixed },
      "wallet" => { "bps" => rates.wallet_fee_bps, "fixed" => rates.wallet_fee_fixed } }
  end

  # A limit without a maximum is unlimited.
  def limit(limit) = { "name" => limit.name, "used" => optional(limit, :used), "maximum" => optional(limit, :maximum) }

  def card(card)
    card && { "brand" => card.brand, "last4" => card.last4, "exp_month" => card.exp_month, "exp_year" => card.exp_year }
  end

  def money(money) = { "amount_minor" => money.amount_minor, "currency" => money.currency }
  def time(timestamp) = timestamp && Time.at(timestamp.seconds).utc.iso8601
  def optional(message, field) = message.public_send(:"has_#{field}?") ? message[field.to_s] : nil
end
