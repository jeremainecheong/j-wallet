# frozen_string_literal: true

require "json"

module Risk
  # What a shop sees of the checks on payments to it, and how careful it wants
  # them to be. Reasons are said in the shop's words and never name a customer.
  module Shops
    SETTINGS = Sequel[:risk][:shop_settings]
    DAYS = 30
    LATEST = 50
    MAX_GUEST_LIMIT = 10_000_00
    WORDS = {
      "cards" => "Several cards were tried within minutes",
      "declines" => "Many cards were declined in a row",
      "shop_card_testing" => "Somebody was trying out stolen cards at your shop",
      "device" => "The customer was on a browser they had not used before",
      "shared_device" => "Many accounts were used in one browser",
      "usual" => "Much more than this customer usually spends",
      "racing" => "Many payments within minutes",
      "stopped_already" => "This customer had been stopped before that day",
      "new_account_large" => "A large amount from a new account",
      "large_guest" => "A large amount from somebody without an account",
      "disputed" => "The customer had told their bank earlier payments were not theirs",
      "shop_guest_limit" => "Over your limit for paying without an account",
      "blocked_list" => "Known to us from earlier fraud",
      "declined_before" => "Known to us from earlier fraud"
    }.freeze
    OTHER = "It did not look right to us"
    STATUS = { "OPEN" => "CHECKING", "APPROVED" => "PAID_OUT", "DECLINED" => "REFUNDED", "CLOSED" => "CLOSED" }.freeze

    class Invalid < StandardError; end

    class << self
      # { strictness:, guest_limit: }
      def settings(db, merchant_id)
        db[SETTINGS].where(merchant_id:).select(:strictness, :guest_limit).first || { strictness: "STANDARD", guest_limit: nil }
      end

      def update(db, merchant_id, strictness:, guest_limit:, by:)
        raise Invalid, "choose how careful to be" unless Judge::STRICTNESS.key?(strictness)

        fits = guest_limit.nil? || guest_limit.between?(1_00, MAX_GUEST_LIMIT)
        raise Invalid, "the limit must be between $1 and $10,000" unless fits

        row = { strictness:, guest_limit:, updated_by: by, updated_at: Sequel.function(:now) }
        db[SETTINGS].insert_conflict(target: :merchant_id, update: row).insert(merchant_id:, **row)
      end

      # The last 30 days: how much was checked and stopped, what is kept back
      # now, and the latest payments of either kind.
      def overview(db, merchant_id)
        stopped = stopped(db, merchant_id)
        open = db[Reviews::TABLE].where(merchant_id:, operation: PAYMENTS, status: "OPEN")
        { checked: recent(db, merchant_id).count, stopped: stopped.count, stopped_amount: stopped.sum(:amount).to_i,
          checking: open.count, checking_amount: open.sum(:amount).to_i, payments: latest(db, merchant_id, stopped) }
      end

      def words(reasons)
        list = reasons.is_a?(String) ? JSON.parse(reasons) : reasons
        list.map { WORDS.fetch(family(it["rule"]), OTHER) }.uniq
      end

      private

      def recent(db, merchant_id)
        db[Writer::ASSESSMENTS].where(merchant_id:, operation: PAYMENTS)
                               .where { created_at > Sequel.lit("now() - ?::INTERVAL", "#{DAYS} days") }
      end

      def stopped(db, merchant_id) = recent(db, merchant_id).where(action: "BLOCK", enforced: true)

      # A held payment is in reviews, with what became of it. One the card's
      # bank never let through was not a sale and is left out.
      def latest(db, merchant_id, stopped)
        columns = %i[order_id amount currency reasons created_at]
        held = db[Reviews::TABLE].where(merchant_id:, operation: PAYMENTS, status: STATUS.keys).exclude(hold_id: nil)
        rows = held.reverse(:created_at).limit(LATEST).select(*columns, :status).all
        rows.each { it[:status] = STATUS.fetch(it[:status]) }
        rows += stopped.reverse(:created_at).limit(LATEST).select(*columns).all.map { it.merge(status: "STOPPED") }
        rows.sort_by { it[:created_at] }.last(LATEST).reverse.map { |row| row.merge(reasons: words(row[:reasons])) }
      end

      def family(id) = Rules.all.find { it.id == id }&.family || id
    end
  end
end
