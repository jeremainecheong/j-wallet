# frozen_string_literal: true

module Subscriptions
  # What follows from a payment. Orders calls paid and refused in the
  # payment's own transaction, holding the order, so a subscription and its
  # money can never disagree.
  module Outcomes
    # Trying these again cannot help: the buyer has to act. The list follows
    # what Stripe and the card networks say must not be retried.
    FINAL = %w[
      authentication_required card_not_supported card_removed expired_card incorrect_number invalid_account
      invalid_number lost_card pickup_card restricted_card revocation_of_all_authorizations
      revocation_of_authorization stolen_card stop_payment_order
    ].freeze

    module_function

    def paid(db, order)
      record = record_for(db, order)
      charge = record.charge
      joining = record.status == "JOINING"
      switching = record.switching?
      record.update_charge(status: "PAID", paid_at: Sequel::CURRENT_TIMESTAMP, next_try_at: nil)
      return Switch.paid(db, record, charge) if switching

      record.update(status: "ACTIVE", period_start: charge[:period_start], period_end: charge[:period_end], resumes_at: nil,
                    reminded_for: nil, stopped_by: record.row[:ends] || record.row[:pauses] ? record.row[:stopped_by] : nil)
      News.event(db, joining ? "created" : "renewed", record, order: order[:id])
      News.email(db, "started", record, record.row[:id], next_at: record.row[:period_end]) if joining
    end

    # A card said no.
    def refused(db, order)
      attempt = Payments::CardPayments.latest_for_order(db, order[:id])
      refuse(db, record_for(db, order), code: attempt["failure_code"] || "card_declined",
                                        with_buyer: attempt["recurring"] == "SETUP")
    end

    # Also for a "no" that came before any payment (Collect::Refusal).
    def refuse(db, record, code:, with_buyer: false)
      return record.cancel(by: "JWALLET", reason: "first_payment_failed") if record.status == "JOINING"
      # Still on the plan they had, which is paid for.
      return drop(record) if record.switching?
      # They asked to end it while the payment was under way.
      return record.cancel(by: record.row[:stopped_by], reason: "requested") if record.row[:ends]
      return drop(record) if with_buyer && record.status == "PAUSED"

      charge = record.update_charge(failure_code: code, **(FINAL.include?(code) ? { next_try_at: nil } : {}))
      # A try by hand changes nothing about the ones to come.
      return record.update(due_at: next_step(charge)) if with_buyer
      return record.cancel(by: "JWALLET", reason: "payment_failed") if over?(charge)

      record.update(status: "PAST_DUE", due_at: next_step(charge), pauses: false, resumes_at: nil, stopped_by: nil)
      tell(db, record)
    end

    def drop(record)
      record.drop_charge
      record.update
    end

    def tell(db, record)
      charge = record.charge
      News.event(db, "payment_failed", record, order: charge[:order_id], failure_code: charge[:failure_code],
                                               next_try_at: charge[:next_try_at]&.to_i)
      News.email(db, "payment_failed", record, "#{charge[:id]}/#{charge[:tries]}",
                 failure_code: charge[:failure_code], next_try_at: charge[:next_try_at], ends_at: charge[:retry_until])
    end

    # Out of tries. A card that will never work waits for the buyer until then.
    def over?(charge) = charge[:next_try_at].nil? && !FINAL.include?(charge[:failure_code])
    def next_step(charge) = charge[:next_try_at] || charge[:retry_until]

    def record_for(db, order)
      id = db[CHARGES].where(id: order[:subscription_charge_id]).get(:subscription_id)
      Record.lock!(db, id)
    end
    private_class_method :drop, :tell, :over?, :next_step, :record_for
  end
end
