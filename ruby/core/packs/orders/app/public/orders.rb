# frozen_string_literal: true

require "securerandom"

# Orders: what a merchant asked a buyer to pay. Payments execute them; this
# pack owns their state (CREATED -> COMPLETED, or VOIDED).
module Orders
  TABLE = Sequel[:orders][:orders]
  LINES = Sequel[:orders][:order_lines]
  EVENTS_TOPIC = "jwallet.payments.v1"
  INTENTS = %w[CAPTURE AUTHORIZE].freeze
  # Columns that say that paying an order also changes something else.
  BESIDES = %i[prepaid_kind payment_link_id discount_id subscription_charge_id invoice_id].freeze

  class NotFound < StandardError; end
  class InvalidRequest < StandardError; end
  # The order is not in a state that can be paid (already paid, voided).
  class NotPayable < StandardError; end
  # The payment link it came from, or a product in it, has nothing left to sell.
  class SoldOut < NotPayable; end
  # The order's discount code stopped working after it was put on the order.
  class DiscountGone < NotPayable; end
  # The order no longer costs what the buyer agreed to pay.
  class PriceChanged < NotPayable; end

  @subscriptions = nil
  @prepaid = nil

  module_function

  # The handler for orders that pay for a period of a subscription. It gets
  # paid(db, order) and refused(db, order), in the payment's own transaction.
  def register_subscriptions(handler)
    @subscriptions = handler
  end

  # The handler for the part of an order that prepaid money covers, and for
  # orders that sell it. It gets claimed(db, order), given_back(db, order),
  # repriced(db, order), which returns the row, and paid(db, order, payment_id),
  # each in the caller's transaction.
  def register_prepaid(handler)
    @prepaid = handler
  end

  # Creates an order once per idempotency key. Returns the order as a Hash
  # with string keys. PaymentLinks passes payment_link_id. lines, from Tax.quote, say what it is for and what tax is in it.
  def create(db, actor:, key:, merchant_id:, intent:, amount:, merchant_reference: "", return_url: "", payment_link_id: nil,
             lines: nil)
    raise InvalidRequest, "intent must be one of #{INTENTS.join(', ')}" unless INTENTS.include?(intent)
    raise InvalidRequest, "amount must be positive" unless amount.positive?

    ReturnUrl.validate!(return_url)
    # Any three letters pass the Money check; an order in a currency with no
    # platform accounts could be created but never paid or settled.
    raise InvalidRequest, "currency #{amount.currency} is not supported" unless Ledger.supported_currency?(db, amount.currency)

    params = { merchant_id:, intent:, amount_minor: amount.amount_minor, currency: amount.currency, merchant_reference: }
    # Only when given, so keys used before return_url existed still replay.
    params[:return_url] = return_url unless return_url.empty?
    params[:payment_link_id] = payment_link_id if payment_link_id
    params[:lines] = lines if lines
    attributes = { merchant_id:, intent:, amount:, merchant_reference:, return_url: }
    # Plain orders that are asked for at about the same time share one transaction.
    answer = payment_link_id || lines ? OrderGroup::ALONE : OrderGroup.create(db, actor:, key:, params:, **attributes)
    return answer unless answer == OrderGroup::ALONE

    Jwallet::Shared::Db.transaction(db) do
      Idempotency.run(db, actor:, operation: "orders.create", key:, params:) do
        to_h(create_within(db, **attributes, payment_link_id:, lines:))
      end
    end
  end

  # The same inside the caller's transaction, for packs that sell in their own
  # way. No payment can start after pay_before. location_id is where it was sold,
  # already checked to be the merchant's (Locations.find!). stock is what the
  # order takes out of stock, {product id => how many}. Without lines, an order of
  # a shop that charges tax is one amount with its default tax inside. Returns the row.
  def create_within(db, merchant_id:, intent:, amount:, merchant_reference: "", return_url: "", payment_link_id: nil,
                    pay_before: nil, location_id: nil, tip: 0, subscription_charge_id: nil, invoice_id: nil,
                    stock: {}, lines: nil, prepaid_kind: nil)
    Jwallet::Shared::Db.require_transaction!(db)
    merchant = Merchants.lock_payable!(db, merchant_id)
    order = db[TABLE].returning.insert(id: Jwallet::Shared::Ids.fresh, merchant_id: merchant[:id], intent:,
                                       amount: amount.amount_minor, currency: amount.currency, merchant_reference:,
                                       return_url:, payment_link_id:, pay_before:, location_id:,
                                       tip_amount: tip, subscription_charge_id:, invoice_id:, prepaid_kind:,
                                       holds_stock: stock.any?).first
    Lines.add!(db, order, lines || Lines.for_amount(db, merchant, order))
    Catalog::Stock.plan(db, order[:id], stock) if stock.any?
    publish(db, "order.created", order)
    order
  end

  def find!(db, order_id)
    raise NotFound, "order #{order_id} not found" unless Jwallet::Shared::Ids.uuid?(order_id)

    db[TABLE].where(id: order_id).first or raise NotFound, "order #{order_id} not found"
  end

  # What is left for a card or balance to pay.
  def due(order) = order[:amount] - order[:prepaid_amount]

  # What the order is for, in order: rows of LINES. Empty for an order made
  # with just an amount at a shop that charges no tax. Read only.
  def lines(db, order_id) = db[LINES].where(order_id:).order(:position).all

  # For use inside the transaction that pays the order. Takes an exclusive
  # lock on the order row, so two payments for one order queue and the second
  # sees COMPLETED, then checks the order can be paid. An order from a payment
  # link takes its unit here, one for products takes them out of stock and one
  # with a discount code counts its use, so none goes over its limit; reopen!
  # and void! give them back.
  #
  # expected is what the buyer agreed to pay now in minor units (due), nil when the
  # caller did not say. The block, called only when it matters, returns who
  # pays: nil without an account. Returns the row.
  def lock_for_payment!(db, order_id, expected: nil, &buyer)
    order = lock_unpaid!(db, order_id)
    raise PriceChanged, "order #{order_id} now costs #{due(order)}, not #{expected}" if expected && expected != due(order)

    claim!(db, order, &buyer)
    order
  end

  # Locks an order that nobody has started to pay, or refuses. Returns the row.
  def lock_unpaid!(db, order_id)
    order = lock!(db, order_id)
    return order if order[:status] == "CREATED"

    Merchants.lock_here!(db, order[:merchant_id]) # a copy of a shop that lives elsewhere must not have the last word
    raise NotPayable, "order #{order_id} is #{order[:status]}"
  end

  # Sets what a locked, unpaid order costs with this discount row, or without
  # one when nil. off is what it takes away. Returns the changed row.
  def reprice!(db, order, discount, off: 0)
    Jwallet::Shared::Db.require_transaction!(db)
    amount = order[:amount] + order[:discount_amount] - off
    full_lines = Lines.reprice!(db, order, amount)
    # The prepaid part is worked out again below, and must never exceed the amount.
    row = db[TABLE].where(id: order[:id], status: "CREATED").returning
                   .update(amount:, prepaid_amount: 0, discount_amount: off, discount_id: discount&.fetch(:id),
                           discount_code: discount&.fetch(:code),
                           full_lines: off.positive? ? full_lines : nil)
                   .first or raise NotPayable, "order #{order[:id]} changed while being priced"
    order[:prepaid_amount].positive? ? @prepaid.repriced(db, row) : row
  end

  # Sets how much of a locked, unpaid order prepaid money covers. For Prepaid.
  def set_prepaid!(db, order, amount)
    Jwallet::Shared::Db.require_transaction!(db)
    return order if order[:prepaid_amount] == amount

    db[TABLE].where(id: order[:id], status: "CREATED").returning.update(prepaid_amount: amount).first or
      raise NotPayable, "order #{order[:id]} changed while being priced"
  end

  # What discounts are worked out on: the price without the tip.
  def price_before_discount(order) = order[:amount] + order[:discount_amount] - order[:tip_amount]

  # Takes an exclusive lock on the order row whatever its status, for flows
  # that check the status themselves (funding plans). Returns the row.
  def lock!(db, order_id)
    Jwallet::Shared::Db.require_transaction!(db)
    raise NotFound, "order #{order_id} not found" unless Jwallet::Shared::Ids.uuid?(order_id)

    db[TABLE].where(id: order_id).for_update.first or raise NotFound, "order #{order_id} not found"
  end

  # Marks a locked order APPROVED because a buyer approved a funding plan for
  # it, or replaced the plan they approved before. Takes the row from lock!.
  def approve_plan!(db, order, &)
    Jwallet::Shared::Db.require_transaction!(db)
    return if order[:status] == "APPROVED"

    claim!(db, order, &)
    approve!(db, order[:id])
  end

  # Marks a locked order paid. Must run in the same transaction as the payment.
  # A card payment completes an APPROVED order (see approve!); so does a
  # funding plan, whose approval also marks the order APPROVED.
  def complete!(db, order_id, payment_id:)
    Jwallet::Shared::Db.require_transaction!(db)
    row = db[TABLE].where(id: order_id, status: %w[CREATED APPROVED]).returning
                   .update(status: "COMPLETED", completed_at: Sequel::CURRENT_TIMESTAMP).first or
      raise NotPayable, "order #{order_id} changed while being paid"
    publish(db, "order.completed", row, payment_id:)
    @prepaid.paid(db, row, payment_id) if row[:prepaid_amount].positive? || row[:prepaid_kind]
    @subscriptions.paid(db, row) if row[:subscription_charge_id]
    InvoiceBalance.add_order!(db, row)
  end

  # For a caller that is about to pay many orders: {id => {merchant_id:,
  # currency:}}, which never change. A Bulk::Reading.
  def parties(db, order_ids)
    asked = Jwallet::Shared::Bulk.rows_sql(db, ["UUID"], order_ids.zip)
    sql = "SELECT o.id, o.merchant_id, o.currency FROM #{asked} INNER LOOKUP JOIN orders.orders AS o ON o.id = v.c0"
    Jwallet::Shared::Bulk::Reading.of(sql) { |rows| rows.to_h { [it[:id], it] } }
  end

  # For a transaction that pays many orders: a Bulk::Reading that locks them and gives {id => row}.
  # Whoever pays one of them asks check_payable! first, and pays only those
  # that are plain? with complete_all_sql.
  def lock_all(db, order_ids)
    Jwallet::Shared::Db.require_transaction!(db)
    Jwallet::Shared::Bulk.finding(db, TABLE, order_ids, mode: :update)
  end

  # Paying it changes nothing but the order itself: no supply to take from, no
  # prepaid money, invoice or subscription that has to hear of it.
  def plain?(order)
    order[:prepaid_amount].zero? && !order[:holds_stock] && BESIDES.none? { order[it] }
  end

  # The checks of lock_for_payment! on a locked, plain order.
  def check_payable!(order, expected: nil)
    raise NotPayable, "order #{order[:id]} is #{order[:status]}" unless order[:status] == "CREATED"
    raise PriceChanged, "order #{order[:id]} now costs #{due(order)}, not #{expected}" if expected && expected != due(order)

    check_in_time!(order)
  end

  # complete! for many locked, plain orders. paid: [{order: row, payment_id:, traceparent:}, ...].
  # Returns the UPDATE, and the events for Outbox.insert_all_sql.
  def complete_all_sql(db, paid)
    ids = Jwallet::Shared::Bulk.rows_sql(db, ["UUID"], paid.map { [it[:order][:id]] })
    update = "UPDATE orders.orders AS o SET status = 'COMPLETED', completed_at = now() FROM #{ids} WHERE o.id = v.c0"
    events = paid.map do |payment|
      order = payment[:order].merge(status: "COMPLETED")
      { **event("order.completed", order, payment_id: payment[:payment_id]), traceparent: payment[:traceparent] }
    end
    [update, events]
  end

  # One merchant's orders, newest first. starting_after is the last order id
  # of the previous page. Returns [rows, has_more].
  # payment_link_id narrows the list to that link's orders.
  def list(db, merchant_id:, limit: 10, starting_after: nil, payment_link_id: nil)
    limit = 10 if limit.to_i.zero?
    raise InvalidRequest, "limit must be between 1 and 100" unless limit.between?(1, 100)

    merchant = Merchants.find!(db, merchant_id)
    scope = db[TABLE].where(merchant_id: merchant[:id])
    unless payment_link_id.to_s.empty?
      raise InvalidRequest, "payment_link must be a payment link's id" unless Jwallet::Shared::Ids.uuid?(payment_link_id)

      scope = scope.where(payment_link_id:)
    end
    if starting_after && !starting_after.empty?
      cursor = find!(db, starting_after)
      raise InvalidRequest, "starting_after must be one of this merchant's orders" unless cursor[:merchant_id] == merchant[:id]

      # Row-value comparison keeps the page stable when two orders share a timestamp.
      scope = scope.where(Sequel.lit("(created_at, id) < (?, ?)", cursor[:created_at], cursor[:id]))
    end
    rows = scope.reverse(:created_at, :id).limit(limit + 1).all
    [rows.first(limit), rows.length > limit]
  end

  # Marks a CREATED order APPROVED: a card payment for it is in flight, so no
  # other payment may start. Must run in the transaction that starts it.
  def approve!(db, order_id)
    Jwallet::Shared::Db.require_transaction!(db)
    db[TABLE].where(id: order_id, status: "CREATED").update(status: "APPROVED") == 1 or
      raise NotPayable, "order #{order_id} changed while being approved"
  end

  # Returns an APPROVED order to CREATED after its card payment was declined
  # or canceled, so the buyer may pay again. A no-op in any other state.
  def reopen!(db, order_id)
    Jwallet::Shared::Db.require_transaction!(db)
    order = db[TABLE].where(id: order_id, status: "APPROVED").returning.update(status: "CREATED").first
    return unless order

    give_back!(db, order)
    @subscriptions.refused(db, order) if order[:subscription_charge_id]
  end

  # Voids an order whose authorization was released. A no-op if already voided.
  def void!(db, order_id, reason:)
    Jwallet::Shared::Db.require_transaction!(db)
    before = db[TABLE].where(id: order_id, status: %w[CREATED APPROVED]).for_update.first or return
    order = db[TABLE].where(id: order_id).returning.update(status: "VOIDED").first
    give_back!(db, order) if before[:status] == "APPROVED"
    publish(db, "order.voided", order, reason:)
  end

  def merchant_id_of(db, order_id) = db[TABLE].where(id: order_id).get(:merchant_id)

  def to_h(row)
    {
      "id" => row[:id], "merchant_id" => row[:merchant_id], "intent" => row[:intent], "amount_minor" => row[:amount],
      "currency" => row[:currency], "status" => row[:status], "merchant_reference" => row[:merchant_reference],
      "return_url" => row[:return_url], "payment_link_id" => row[:payment_link_id],
      "location_id" => row[:location_id], "invoice_id" => row[:invoice_id],
      "created_at" => row[:created_at]&.utc&.iso8601(6),
      "discount_code" => row[:discount_code], "discount_minor" => row[:discount_amount],
      "prepaid_minor" => row[:prepaid_amount], "prepaid_kind" => row[:prepaid_kind]
    }
  end

  # The merchant-facing order object carried in events. It has the same shape
  # as the REST API's order resource, so webhooks can embed it unchanged.
  def event_object(row)
    {
      "id" => row[:id], "object" => "order", "amount" => row[:amount], "currency" => row[:currency].downcase,
      "intent" => row[:intent].downcase, "status" => row[:status].downcase,
      "merchant_reference" => row[:merchant_reference], "payment_link" => row[:payment_link_id], "invoice" => row[:invoice_id],
      "discount" => row[:discount_id] && { "code" => row[:discount_code], "amount" => row[:discount_amount] },
      "created" => row[:created_at].to_i
    }
  end

  # Every merchant-visible order event goes to EVENTS_TOPIC keyed by order id,
  # with merchant_id at the top level for routing (webhook_dispatcher). event is
  # for Outbox.insert_all_sql.
  def publish(db, event_type, row, **extra)
    Jwallet::Shared::Outbox.append(db, **event(event_type, row, **extra))
  end

  def event(event_type, row, **extra)
    { topic: EVENTS_TOPIC, partition_key: row[:id], event_type:,
      payload: { merchant_id: row[:merchant_id], order: event_object(row), **extra } }
  end

  # What starting to pay takes from a limited supply, and back again.
  def claim!(db, order, &)
    check_in_time!(order)
    PaymentLinks.take_unit!(db, order)
    Catalog::Stock.take!(db, order[:id]) if order[:holds_stock]
    Discounts.claim!(db, order, &)
    @prepaid.claimed(db, order) if order[:prepaid_amount].positive?
  rescue Catalog::SoldOut => e
    raise SoldOut, e.message
  end

  def give_back!(db, order)
    PaymentLinks.return_unit!(db, order)
    Catalog::Stock.give_back!(db, order[:id]) if order[:holds_stock]
    Discounts.give_back!(db, order)
    @prepaid.given_back(db, order) if order[:prepaid_amount].positive?
  end

  def check_in_time!(order)
    return if order[:pay_before].nil? || order[:pay_before] > Time.now

    raise NotPayable, "order #{order[:id]} was not paid in time"
  end
  private_class_method :publish, :claim!, :give_back!, :check_in_time!
end
