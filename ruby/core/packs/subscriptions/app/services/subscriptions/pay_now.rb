# frozen_string_literal: true

module Subscriptions
  # The buyer pays by hand: what is overdue, or the first period after a pause.
  class PayNow
    def initialize(db, now:)
      @db = db
      @now = now
    end

    # amount is what the buyer was shown.
    def call(actor:, key:, id:, buyer_id:, amount:)
      mine = Subscriptions.find_for!(@db, id, buyer_id:)
      risk = Collect.check(@db, actor:, key:, plan: @db[PLANS].where(id: mine[:plan_id]).first,
                                **mine.slice(:buyer_id, :method, :card_id))
      result = Idempotency.settle(@db, actor:, operation: "subscriptions.pay", key:, params: { id:, buyer_id:, amount: },
                                       refusals: Join::REFUSALS) do
        record = Record.lock!(@db, id)
        check!(record, amount)
        resume(record) if record.status == "PAUSED"
        { "subscription_id" => id, "attempt" => Collect.new(@db).call(record, with_buyer: true, risk:) }
      end
      risk.record(result.dig("attempt", "attempt_id"))
      result
    end

    private

    def check!(record, amount)
      raise Refused, "payment_under_way" if record.in_flight?
      raise Refused, "not_now" unless %w[PAST_DUE PAUSED].include?(record.status)
      raise Refused, "not_theirs" if record.status == "PAUSED" && record.row[:stopped_by] != "BUYER"
      raise Refused, "plan_closed" if record.plan[:status] == "ENDED"
      raise Refused, "offer_changed" unless amount == record.plan[:amount]
    end

    def resume(record)
      bill = Bill.new(@db, now: @now)
      bill.open(record, number: bill.next_number(record), restart: true)
    end
  end
end
