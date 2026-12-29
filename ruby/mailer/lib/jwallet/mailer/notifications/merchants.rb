# frozen_string_literal: true

module Jwallet
  module Mailer
    class Notifications
      # What a shop's team is told: payouts, disputes and their plan.
      module Merchants
        HANDLERS = {
          "payout.paid" => :payout_paid,
          "payout.failed" => :payout_failed,
          "payout.updated" => :payout_slower,
          "merchant.payout_account_updated" => :payout_account_changed,
          "dispute.created" => :dispute_opened,
          "dispute.closed" => :dispute_closed,
          "billing.invoice_paid" => :invoice_paid,
          "billing.payment_failed" => :billing_failed
        }.freeze

        private

        def payout_paid(payload, at)
          to_merchant(payload, "payout_paid", payload.fetch("payout_id"), payout_id: payload["payout_id"], at:)
        end

        def payout_failed(payload, _at)
          to_merchant(payload, "payout_failed", payload.fetch("payout_id"), payout_id: payload["payout_id"])
        end

        # An instant payout that goes the standard way after all.
        def payout_slower(payload, _at)
          to_merchant(payload, "payout_slower", payload.fetch("payout_id"), payout_id: payload["payout_id"],
                                                                            waived_fee_minor: payload["waived_fee_minor"])
        end

        def payout_account_changed(payload, _at)
          write_to_merchant(payload, "payout_account_changed", "#{payload.fetch('merchant_id')}/#{payload.fetch('changed_at')}",
                            **payload.slice("bank_name", "last4", "changed_at").transform_keys(&:to_sym))
        end

        def dispute_opened(payload, _at)
          to_merchant(payload, "dispute_opened", payload.fetch("dispute_id"), dispute_id: payload["dispute_id"],
                                                                              reason: payload["reason"],
                                                                              evidence_due_by: payload["evidence_due_by"])
        end

        def dispute_closed(payload, _at)
          to_merchant(payload, "dispute_closed", payload.fetch("dispute_id"), dispute_id: payload["dispute_id"],
                                                                              disposition: payload["disposition"])
        end

        # What the shop pays us. The account may cover a test and a live
        # merchant; one of them stands for it.
        def invoice_paid(payload, at)
          to_merchant({ **payload, "merchant_id" => payload.fetch("billing_merchant_id") }, "invoice_paid",
                      payload.fetch("invoice_id"), number: payload["number"], description: payload["description"], at:)
        end

        def billing_failed(payload, _at)
          merchant_id = payload.fetch("billing_merchant_id")
          Contacts.merchant_emails(@db, merchant_id).map do |email|
            key = "billing_failed/#{payload.fetch('account_id')}/#{payload.fetch('period_start')}/#{email}"
            Queue.enqueue(@db, template: "billing_failed", to: email, dedupe_key: key, owner: "merchant:#{merchant_id}",
                               data: { plan: payload.fetch("plan_name") })
          end
        end

        def to_merchant(payload, template, record_id, **)
          write_to_merchant(payload, template, record_id, **amount(payload), **)
        end

        # One email per contact, each with its own key.
        def write_to_merchant(payload, template, record_id, **data)
          merchant_id = payload.fetch("merchant_id")
          merchant = @db[Sequel[:onboarding][:merchants]].where(id: merchant_id).get(:name)
          Contacts.merchant_emails(@db, merchant_id).map do |email|
            Queue.enqueue(@db, template:, to: email, dedupe_key: "#{template}/#{record_id}/#{email}",
                               owner: "merchant:#{merchant_id}", data: { merchant:, **data })
          end
        end
      end
    end
  end
end
