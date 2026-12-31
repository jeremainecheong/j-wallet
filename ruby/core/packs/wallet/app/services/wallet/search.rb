# frozen_string_literal: true

require "bigdecimal"

module Wallet
  # Finds entries in the wallet's activity by kind, words and dates, newest
  # first and paged like History.
  #
  # What a row says (a shop, a person, what was bought) lives in many tables,
  # so rows are read and explained a step at a time and matched here. Most
  # searches find enough in the first step, so it is a small one. One request
  # looks at no more than all STEPS: a page can come back short, even empty,
  # with a cursor to look further back.
  class Search
    STEPS = [250, 750, 1_000].freeze
    MAX_WORDS = 6
    MAX_LENGTH = 100
    LINES = Sequel[:orders][:order_lines]
    BEFORE_ALL = "00000000-0000-0000-0000-000000000000"

    # What people call each kind of movement.
    NAMES = {
      test_funds: "added test money", card_top_up: "added top-up topup card", bank_top_up: "added top-up topup bank",
      top_up_returned: "returned top-up topup", owed_repaid: "repaid", transfer_sent: "sent", transfer_received: "received",
      order_payment: "purchase paid", card_payment: "purchase paid card", payment_released: "released back",
      refund: "refund", card_refund: "refund card",
      prepaid_payment: "purchase paid prepaid gift card deal", prepaid_refund: "refund prepaid",
      pot_deposit: "savings pot saved", pot_withdrawal: "savings pot", round_up: "savings pot round-ups roundups"
    }.freeze
    KINDS = [*NAMES.keys, :other].freeze

    # from and before: Times; from is included, before is not.
    def initialize(db, wallet, kinds: [], words: "", from: nil, before: nil)
      @db = db
      @wallet = wallet
      @kinds = kinds
      raise InvalidRequest, "Search for something shorter" if words.to_s.length > MAX_LENGTH

      @words = words.to_s.downcase.split.first(MAX_WORDS)
      @from = from
      @before = before
    end

    def page(limit:, cursor: nil)
      before_at, before_id = start(cursor)
      found = []
      STEPS.each do |step|
        rows = History.movements(@db, @wallet, before_at:, before_id:, limit: step)
        recent = @from ? rows.take_while { it[:created_at] >= @from } : rows
        found.concat(matching(recent))
        return History::Page.new(entries: found.first(limit), next_cursor: cursor_at(found[limit - 1])) if found.size > limit
        return History::Page.new(entries: found, next_cursor: nil) if recent.size < step

        before_at, before_id = History.position(rows.last)
      end
      History::Page.new(entries: found, next_cursor: History.encode(before_at, before_id))
    end

    private

    def start(cursor)
      return History.decode(cursor) unless cursor.to_s.empty?

      @before ? [@before.utc.iso8601(6), BEFORE_ALL] : History::NEWEST
    end

    def cursor_at(entry) = History.encode(*History.position(entry.to_h))

    def matching(rows)
      rows = rows.select { @kinds.include?(History.kind(it)) } if @kinds.any?
      return [] if rows.empty?

      entries = Explain.new(@db, @wallet).call(rows).map { History.entry(it) }
      return entries if @words.empty?

      bought = bought(entries)
      entries.select do |entry|
        text = text(entry, bought[entry.order_id])
        @words.all? { text.include?(it) }
      end
    end

    def text(entry, items)
      amount = format("%.2f", BigDecimal(entry.amount.amount_minor.abs) / 100)
      [entry.merchant_name, entry.counterparty_email, entry.order_reference, entry.note, entry.pot_name, entry.card_brand,
       entry.card_last4, entry.bank_name, entry.bank_last4, NAMES[entry.kind], *items,
       "$#{amount}", "$#{amount.gsub(/(\d)(?=(\d{3})+\.)/, '\1,')}"].join(" ").downcase
    end

    # Order id => the names of what was in it.
    def bought(entries)
      ids = entries.filter_map(&:order_id).uniq
      return {} if ids.empty?

      @db[LINES].where(order_id: ids, kind: "SALE").select_map(%i[order_id name]).group_by(&:first)
                .transform_values { |lines| lines.map(&:last) }
    end
  end
end
