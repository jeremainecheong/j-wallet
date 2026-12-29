# frozen_string_literal: true

require "json"
require "securerandom"

module Store
  # Orders placed ahead in a store and collected by hand. Each one is an
  # ordinary order underneath and counts for the shop only once that order is
  # COMPLETED: until then nobody but the customer sees it.
  module Pickups
    TABLE = Sequel[:orders][:store_orders]
    # To find a card and pay. Longer would keep a pickup time from others.
    HOLD = 15 * 60
    MAX_LINES = 40
    MIN_TOTAL = 50 # the least a card can be charged
    MAX_TOTAL = 1_000_000
    MAX_NAME = 40
    MAX_NOTE = 200
    # What staff do, and when it happened. They may also step back after a slip of the finger.
    STAGES = { "NEW" => nil, "PREPARING" => :started_at, "READY" => :ready_at, "COLLECTED" => :closed_at }.freeze
    WAITING = %w[NEW PREPARING READY].freeze
    # An order nobody closed leaves the queue after this; it is still in the list.
    FORGOTTEN = 2 * 24 * 60 * 60
    MAX_QUEUE = 200
    # None that is easily taken for another.
    LETTERS = %w[A B C D E F G H J K L M N P R T W X Y].freeze

    module_function

    # Places an order once per idempotency key, to be paid like any other.
    # lines are {item_id:, choices:, quantity:}, subtotal what the page showed,
    # with any tax the shop adds to its prices,
    # pickup_at one of the times on offer or nil for as soon as possible.
    # follow_url is the address customers follow their order at, up to its code.
    # Returns the order's code.
    def place(db, actor:, key:, slug:, lines:, subtotal:, customer:, follow_url:, pickup_at: nil, note: "", email: "",
              buyer_id: nil)
      customer = words!(customer, MAX_NAME, "name")
      raise InvalidRequest, "a name is required" if customer.empty?

      contact = { customer:, note: words!(note, MAX_NOTE, "note"), email: email!(email), buyer_id: }
      params = { slug:, lines:, subtotal:, pickup_at: pickup_at&.to_i, **contact }
      Jwallet::Shared::Db.transaction(db) do
        Idempotency.run(db, actor:, operation: "store.order", key:, params:) do
          store = taking_orders!(db, slug)
          priced = price(db, store, lines, subtotal)
          { "code" => insert(db, store, priced, follow_url, **time!(db, store, pickup_at), **contact) }
        end
      end.fetch("code")
    end

    # What the customer follows. Whoever has the address may see it.
    def follow(db, code:)
      row = rows(db).where(code: code.to_s.downcase).first or raise NotFound, "store order #{code} not found"
      with_refunds(db, [parse(row)]).first
    end

    # One of the shop's own paid orders.
    def find!(db, merchant_id:, id:)
      known = [merchant_id, id].all? { Jwallet::Shared::Ids.uuid?(it) }
      row = paid(db, merchant_id).where(Sequel[:p][:id] => id).first if known
      row ? with_refunds(db, [parse(row)]).first : raise(NotFound, "store order #{id} not found")
    end

    # What the shop has to make and hand over, soonest first.
    def queue(db, merchant_id:)
      due = paid(db, merchant_id).where(stage: WAITING).where { pickup_at > Time.now - FORGOTTEN }
      with_refunds(db, due.order(:pickup_at, Sequel[:p][:id]).limit(MAX_QUEUE).map { parse(it) })
    end

    # Collected and cancelled ones, latest first. Returns [orders, has_more].
    def closed(db, merchant_id:, limit: 20, starting_after: nil)
      limit = 20 if limit.to_i.zero?
      raise InvalidRequest, "limit must be between 1 and 100" unless limit.between?(1, 100)

      scope = paid(db, merchant_id).exclude(closed_at: nil)
      unless starting_after.to_s.empty?
        after = find!(db, merchant_id:, id: starting_after)
        scope = scope.where(Sequel.lit("(p.closed_at, p.id) < (?, ?)", after[:closed_at], after[:id]))
      end
      found = scope.reverse(:closed_at, Sequel[:p][:id]).limit(limit + 1).map { parse(it) }
      [with_refunds(db, found.first(limit)), found.length > limit]
    end

    # Staff moved it along, or back. The customer hears once that it is ready.
    def move(db, merchant_id:, id:, stage:)
      raise InvalidRequest, "stage must be one of #{STAGES.keys.join(', ')}" unless STAGES.key?(stage)

      Jwallet::Shared::Db.transaction(db) do
        now = lock!(db, merchant_id:, id:)
        raise Refused.new("this order was cancelled", code: "store_order_cancelled") if now[:stage] == "CANCELLED"
        next if now[:stage] == stage

        stamp = STAGES[stage]
        values = { stage:, closed_at: nil }
        values[stamp] = Sequel::CURRENT_TIMESTAMP if stamp
        db[TABLE].where(id:).update(values)
        tell(db, "ready", now) if stage == "READY"
      end
      find!(db, merchant_id:, id:)
    end

    # Whether it may still be cancelled, by: "SHOP" or "CUSTOMER". The caller
    # refunds first and then calls cancel: if something breaks in between, the
    # customer has their money and the shop sees that it was refunded.
    def cancellable!(order, by:)
      raise Refused.new("this order is not paid", code: "store_order_unpaid") unless order[:order_status] == "COMPLETED"
      return if order[:stage] == "CANCELLED"
      raise Refused.new("this order was already collected", code: "store_order_collected") if order[:stage] == "COLLECTED"
      return if by == "SHOP" || order[:stage] == "NEW"

      raise Refused.new("the shop has already started on it", code: "store_order_started")
    end

    # Takes it off the queue and puts what it held back in stock.
    def cancel(db, id:, by:)
      Jwallet::Shared::Db.transaction(db) do
        now = lock!(db, id:)
        next if now[:stage] == "CANCELLED"

        db[TABLE].where(id:).update(stage: "CANCELLED", cancelled_by: by, closed_at: Sequel::CURRENT_TIMESTAMP)
        Catalog::Stock.give_back!(db, now[:order_id])
        tell(db, "cancelled", now) if by == "SHOP"
      end
    end

    # What a store with a limit has already promised from here on.
    def busy(db, store)
      return [] unless store[:slot_limit]

      held = Sequel.|({ Sequel[:o][:status] => %w[APPROVED COMPLETED] }, Sequel[:o][:pay_before] > Time.now)
      rows(db).where(Sequel[:p][:merchant_id] => store[:merchant_id]).exclude(stage: "CANCELLED")
              .where { pickup_at >= Time.now - 3600 }.where(held).exclude(Sequel[:o][:status] => "VOIDED")
              .select_map(Sequel[:p][:pickup_at])
    end

    # When it should be ready. As soon as possible counts from when it was paid.
    def ready_by(order)
      return order[:pickup_at] unless order[:asap] && order[:paid_at]

      [order[:pickup_at], order[:paid_at] + (order[:prep_minutes] * 60)].max
    end

    # UNPAID, PAYING or EXPIRED until the money is there, then how far the shop is.
    def state(order)
      case order[:order_status]
      when "COMPLETED" then order[:stage]
      when "APPROVED" then "PAYING"
      when "VOIDED" then "EXPIRED"
      else order[:pay_before] <= Time.now ? "EXPIRED" : "UNPAID"
      end
    end

    def taking_orders!(db, slug)
      store = Store.open!(db, slug:)
      raise Refused.new("the shop is not taking orders right now", code: "store_paused") if Store.paused?(store)

      store
    end

    def price(db, store, lines, subtotal)
      raise InvalidRequest, "an order needs 1 to #{MAX_LINES} lines" unless lines.size.between?(1, MAX_LINES)

      priced = Catalog::Lines.price(db, Merchants.find!(db, store[:merchant_id]), lines, online_only: true)
      sum = Catalog::Lines.due(priced)
      raise InvalidRequest, "an order must be between #{MIN_TOTAL} and #{MAX_TOTAL}" unless sum.between?(MIN_TOTAL, MAX_TOTAL)
      return priced if sum == subtotal

      raise Refused.new("a price has changed: this now costs #{sum}, not #{subtotal}", code: "store_price_changed")
    rescue Catalog::Gone => e
      raise Refused.new(e.message, code: "store_item_gone")
    rescue Catalog::SoldOut => e
      raise Refused.new(e.message, code: "store_sold_out")
    end

    # Transactions are serializable, so two orders cannot both take the last place in a slot.
    def time!(db, store, asked)
      calendar = Calendar.new(store, busy: busy(db, store))
      return { asap: false, pickup_at: asked } if asked && calendar.offers?(asked)
      raise Refused.new("that pickup time is gone", code: "store_time_gone") if asked

      soonest = calendar.soonest or raise Refused.new("the shop is closed right now", code: "store_closed")
      { asap: true, pickup_at: soonest }
    end

    def insert(db, store, lines, follow_url, **about)
      code = Array.new(PaymentLinks::CODE_LENGTH) { PaymentLinks::CODE_ALPHABET.sample(random: SecureRandom) }.join
      amount = Jwallet::Shared::Money.new(amount_minor: Catalog::Lines.due(lines), currency: Catalog::CURRENCY)
      order = Orders.create_within(db, merchant_id: store[:merchant_id], intent: "CAPTURE", amount:,
                                       merchant_reference: Catalog::Lines.summary(lines), pay_before: Time.now + HOLD,
                                       location_id: store[:location_id], lines: Catalog::Lines.for_order(lines),
                                       stock: Catalog::Lines.stock(lines),
                                       return_url: "#{follow_url}#{code}")
      db[TABLE].insert(id: SecureRandom.uuid, order_id: order[:id], merchant_id: store[:merchant_id], code:,
                       number: "#{LETTERS.sample(random: SecureRandom)}#{SecureRandom.random_number(10..99)}",
                       lines: Sequel.cast(JSON.generate(lines), :jsonb), prep_minutes: store[:prep_minutes], **about)
      code
    end

    # The mailer writes to the customer, and notifies their phone.
    def tell(db, event, order)
      Jwallet::Shared::Outbox.append(db, topic: ::Orders::EVENTS_TOPIC, partition_key: order[:order_id],
                                         event_type: "store_order.#{event}", payload: { store_order_id: order[:id] })
    end

    def lock!(db, **which)
      row = db[TABLE].where(**which).for_update.first if which.values.all? { Jwallet::Shared::Ids.uuid?(it) }
      row or raise NotFound, "store order #{which[:id]} not found"
    end

    def rows(db)
      db[TABLE.as(:p)].join(::Orders::TABLE.as(:o), id: Sequel[:p][:order_id])
                      .select(Sequel[:p].*, Sequel[:o][:status].as(:order_status), Sequel[:o][:amount], Sequel[:o][:currency],
                              Sequel[:o][:discount_amount], Sequel[:o][:discount_code],
                              Sequel[:o][:pay_before], Sequel[:o][:completed_at].as(:paid_at))
    end

    def paid(db, merchant_id)
      rows(db).where(Sequel[:p][:merchant_id] => Merchants.find!(db, merchant_id)[:id], Sequel[:o][:status] => "COMPLETED")
    end

    def with_refunds(db, orders)
      refunded = Refunds.totals_by_order(db, orders.map { it[:order_id] })
      orders.map { it.merge(refunded: refunded.fetch(it[:order_id], 0)) }
    end

    def parse(row)
      lines = row[:lines]
      row.merge(lines: lines.is_a?(String) ? JSON.parse(lines) : lines.to_a.map(&:to_h))
    end

    def words!(text, longest, what)
      words = text.to_s.gsub(Catalog::HIDDEN, " ").squeeze(" ").strip
      raise InvalidRequest, "#{what} must be at most #{longest} characters" if words.length > longest

      words
    end

    def email!(email)
      email = email.to_s.strip.downcase
      return if email.empty?

      Jwallet::Mailer::Queue.address?(email) ? email : raise(InvalidRequest, "that email address does not look right")
    end
    private_class_method :taking_orders!, :price, :time!, :insert, :tell, :lock!, :rows, :paid, :with_refunds, :parse, :words!,
                         :email!
  end
end
