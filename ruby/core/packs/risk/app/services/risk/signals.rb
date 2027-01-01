# frozen_string_literal: true

module Risk
  # Turns what is known about an attempt into plain facts: numbers and yes or
  # no. Rules read these, they are kept with the check, and staff write rules
  # of their own on them (NAMES says what each one means). No database and no
  # clock here, so the past can be scored again exactly as it was.
  class Signals
    # name => [what staff see, unit]
    NAMES = {
      "amount" => %w[Amount money],
      "account_age_days" => ["Days since the customer joined", "number"],
      "guest" => ["Paying without an account", "yes_no"],
      "cards_tried" => ["Different cards tried in 10 minutes", "number"],
      "declines" => ["Cards declined in the last hour", "number"],
      "tries_10m" => ["Things done in 10 minutes", "number"],
      "new_device" => ["Browser first used today", "yes_no"],
      "people_on_device" => ["Customers on this browser today", "number"],
      "times_usual" => ["Times their usual most", "number"],
      "new_recipient" => ["Never sent to them before", "yes_no"],
      "recipient_age_days" => ["Days since the recipient joined", "number"],
      "recipient_senders" => ["People who sent to the recipient today", "number"],
      "card_money_today" => ["Added by card today", "money"],
      "stopped_today" => ["Times stopped today", "number"],
      "disputed_before" => ["Payments they later said were not theirs", "number"],
      "shop_tries_10m" => ["Card payments at the shop in 10 minutes", "number"],
      "shop_declined_share" => ["Share of those declined, in percent", "number"],
      "shop_age_days" => ["Days since the shop joined", "number"],
      "shop_disputes" => ["Sales disputed in 30 days", "number"],
      "shop_sales" => ["Sales in 30 days", "number"],
      "shop_top_customer_share" => ["Share of sales from one customer, in percent", "number"],
      "shop_doubtful_share" => ["Share of sales that looked wrong, in percent", "number"],
      # Seen across everybody's payments (Findings). There only when true.
      "testing_wave" => ["Stolen cards being tried at many shops", "yes_no"],
      "passed_along" => ["Money passed along through them", "yes_no"],
      "card_money_moved" => ["New card money moved in small pieces", "yes_no"],
      "takeover_spree" => ["Paid from accounts that look taken over", "yes_no"],
      "takeover_network" => ["Accounts being emptied from this network", "yes_no"]
    }.freeze

    MINUTE = Windows::MINUTE
    HOUR = Windows::HOUR
    DAY = Windows::DAY
    # Fewer earlier times than this say nothing about what is usual.
    ENOUGH_HISTORY = 3

    def self.from(attempt, picture) = new(attempt, picture).to_h

    def initialize(attempt, picture)
      @attempt = attempt
      @picture = picture
    end

    # Facts that cannot be known are left out, and no rule fires on them.
    def to_h
      facts = { "amount" => @attempt.amount, **(@attempt.operation == "payout" ? shop : person) }
      facts.compact
    end

    private

    def person
      {
        "account_age_days" => age(@picture.account_opened_at), "tries_10m" => within(buyer, 10 * MINUTE).size,
        "new_device" => new_device?, "people_on_device" => people_on_device, "times_usual" => times_usual,
        "stopped_today" => within(buyer, DAY).count(&:stopped?), "disputed_before" => buyer.count { it.outcome == "DISPUTED" },
        **(@attempt.card_key ? cards : {}), **(@attempt.by_card? ? card_payment : {}),
        **(@attempt.operation == "transfer" ? transfer : {}), **@picture.live
      }
    end

    # The most seen from any one angle: a thief changes accounts, or
    # browsers, or addresses, but rarely all three at once.
    def cards
      views = [buyer, *(@attempt.at_counter? ? counter : [rows(:device), network])]
      {
        "cards_tried" => views.map { different_cards(within(it, 10 * MINUTE)) }.max,
        "declines" => views.map { |seen| within(seen, HOUR).count(&:declined?) }.max
      }
    end

    # At the till the sale takes the place of the network, which the customer
    # shares with the whole queue. A phone or tablet passed around pays with
    # many cards, so of the browser only declined ones count.
    def counter = [rows(:device).select(&:declined?), rows(:sale)]

    # Declined cards on the same network, for somebody we do not know yet. A
    # cafe's guests share one, so somebody else's trouble must not become
    # theirs: a browser counts once however often it was declined, not at all
    # once a card of its went through, and none do unless they are the most
    # of the browsers here. A thief who starts afresh for every card is that.
    def network
      return [] unless stranger?

      browsers = by_browser(rows(:address).select { it.card? && !it.stopped? })
      failed = browsers.select { |tries| tries.all?(&:declined?) }.map(&:first)
      failed.size * 2 > browsers.size ? failed.sort_by { -it.seconds } : []
    end

    # A try without a browser's id stands alone.
    def by_browser(rows)
      known, unknown = rows.partition(&:device_key)
      known.group_by(&:device_key).values + unknown.zip
    end

    def different_cards(rows) = (rows.filter_map(&:card_key) | [@attempt.card_key]).size
    def stranger? = @attempt.buyer_id.nil? || age(@picture.account_opened_at).to_i < 1

    # Only what reached the bank. Were blocked tries counted, blocking would
    # give the reason to go on blocking, and a busy shop might never reopen.
    # The counter and the shop's pages are counted apart, so that an attack on
    # one does not close the other. At the counter a sale counts once.
    def card_payment
      tries = within(rows(:shop), 10 * MINUTE).select { it.card? && !it.stopped? }
      sales, online = tries.partition(&:sale_id)
      tries = @attempt.at_counter? ? sales.group_by(&:sale_id).values : online.zip
      { "guest" => @attempt.guest?, "shop_tries_10m" => tries.size,
        "shop_declined_share" => percent(tries.count { it.all?(&:declined?) }, tries.size) }
    end

    def transfer
      others = rows(:recipient).map(&:buyer_id).uniq - [@attempt.buyer_id]
      added = within(buyer, DAY).select { it.operation == "top_up" && it.card? && it.happened? }
      { "new_recipient" => !@picture.sent_before, "recipient_age_days" => age(@picture.recipient_opened_at),
        "recipient_senders" => others.size + 1, "card_money_today" => added.sum(&:amount) }
    end

    def shop
      sales = rows(:shop).select { PAYMENTS.include?(it.operation) && it.happened? }
      total = sales.sum(&:amount)
      by_customer = sales.select(&:buyer_id).group_by(&:buyer_id).transform_values { |list| list.sum(&:amount) }
      doubtful = sales.select { it.action != "ALLOW" || it.outcome == "DISPUTED" }
      { "shop_age_days" => age(@picture.shop_opened_at), "shop_sales" => sales.size,
        "shop_disputes" => sales.count { it.outcome == "DISPUTED" }, "times_usual" => times_usual,
        "shop_top_customer_share" => percent(by_customer.values.max.to_i, total),
        "shop_doubtful_share" => percent(doubtful.sum(&:amount), total) }
    end

    # Only somebody who has signed in from other browsers can have a new one.
    # One that never signed in at all is new too: the session was carried off.
    # Without an address either, the request did not come from a browser.
    def new_device?
      first = @picture.first_device_at
      return false unless first && (@attempt.device_key || @attempt.address_key)
      return true if @picture.device_seen_at.nil?

      @picture.device_seen_at > first && @attempt.at - @picture.device_seen_at < DAY
    end

    def people_on_device = (rows(:device).filter_map(&:buyer_id) | [@attempt.buyer_id].compact).size

    # Against the most they ever did of the same thing: people differ, and
    # each of them has done something large before.
    def times_usual
      kind = @attempt.payment? ? PAYMENTS : [@attempt.operation]
      list = @attempt.operation == "payout" ? rows(:shop) : buyer
      earlier = list.select { kind.include?(it.operation) && it.happened? }.map(&:amount)
      return if earlier.size < ENOUGH_HISTORY

      @attempt.amount.fdiv([earlier.max, 1].max).round(1)
    end

    def buyer = rows(:buyer)
    def rows(part) = @picture.rows[part] || []
    def within(rows, seconds) = rows.take_while { @attempt.at.to_f - it.seconds <= seconds }
    def age(time) = time && [((@attempt.at - time) / DAY).floor, 0].max
    def percent(part, whole) = whole.zero? ? 0 : (100.0 * part / whole).round
  end
end
