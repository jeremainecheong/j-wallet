# frozen_string_literal: true

require "securerandom"

module Jwallet
  module Demo
    # The part of Actions that deals with people's bank accounts.
    module Banking
      def link_bank(buyer, token)
        body = { customer: world.buyer(buyer)["customer_id"] || open_customer(buyer), payment_method: token,
                 payment_method_types: ["us_bank_account"], usage: "off_session", confirm: true,
                 mandate_data: { customer_acceptance: { type: "online", online: { ip_address: "203.0.113.9",
                                                                                  user_agent: "J-Wallet demo" } } } }
        setup = stripe.post("setup_intents", body, key: "demo-link-#{SecureRandom.uuid}")
        method = stripe.get("payment_methods/#{setup.fetch('payment_method')}")
        account = method.fetch("us_bank_account").slice("bank_name", "last4", "account_type", "fingerprint")
        BankAccounts.record(db, buyer_id: id_of(buyer), stripe_payment_method_id: method.fetch("id"),
                                **account.transform_keys(&:to_sym)).fetch("id")
      end

      def unlink_bank(buyer, bank_account_id) = BankAccounts.remove(db, buyer_id: id_of(buyer), id: bank_account_id)

      # Returns the payment, now on its way for a few days.
      def bank_top_up(buyer, bank_account_id, amount)
        started = BankTopups.start(db, actor: Actions::ACTOR, key: key, wallet_id: wallet_of(buyer), bank_account_id:,
                                       amount: usd(amount))
        debit(started.fetch("payment_attempt"))
      end

      def top_up_automatically(buyer, bank_account_id, threshold:, amount:, monthly_cap:)
        AutoTopups.set(db, wallet_id: wallet_of(buyer), bank_account_id:, threshold:, amount:, monthly_cap:)
      end

      # Tops up every wallet that is low and asked for it. Returns the payments.
      def run_automatic_top_ups
        started = AutoTopups.run_due(db)
        story_time(AutoTopups::TABLE, :last_run_at)
        started.map { |attempt| debit(attempt) }
      end

      # Asks Stripe what became of a bank payment, and tells core.
      def hear_from_bank(attempt)
        apply(attempt, stripe.get("payment_intents/#{attempt.fetch('payment_intent_id')}"))
        story_time(BankTopups::TABLE, :returned_at)
      end

      private

      # Bank top-ups go by how long ago the last one ran or came back, so these dates cannot wait for Backdate.
      def story_time(table, column)
        moment = Timeline.moment or return
        admin[table].where(Sequel[column] > moment).update(column => moment)
      end

      def debit(attempt)
        charge(attempt).tap do |sent|
          admin[BankTopups::TABLE].where(payment_attempt_id: sent.fetch("attempt_id"))
                                  .update(expected_on: BankTopups::Calendar.arrival(Timeline.moment || Time.now))
        end
      end
    end
  end
end
