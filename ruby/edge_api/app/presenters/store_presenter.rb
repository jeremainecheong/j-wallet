# frozen_string_literal: true

# A shop's online store and its orders, as staff read them. Amounts are in
# minor units, times in unix seconds.
module StorePresenter
  module_function

  # nil when the shop has not set one up.
  def store(store)
    return if store.merchant_id.empty?

    { "object" => "store", "slug" => store.slug, "url" => StoreLinks.store(store.slug), "published" => store.published,
      "about" => store.about, "address" => store.address, "pickup_note" => store.pickup_note,
      "photo" => store.photo_id.presence, "location" => store.location_id.presence,
      "hours" => store.hours.ranges.map { { "day" => it.day, "opens" => it.opens, "closes" => it.closes } },
      "closed_dates" => store.closed.dates.to_a, "prep_minutes" => store.prep_minutes, "slot_minutes" => store.slot_minutes,
      "slot_limit" => (store.slot_limit if store.has_slot_limit?), "days_ahead" => store.days_ahead,
      "paused_until" => store.paused_until&.seconds, "time_zone" => store.time_zone }
  end

  def order(order)
    times = { "ready_by" => order.ready_by, "created" => order.created_at, "paid" => order.paid_at,
              "started" => order.started_at, "ready" => order.ready_at, "closed" => order.closed_at }
    { "id" => order.id, "object" => "store_order", "number" => order.number, "customer" => order.customer,
      "note" => order.note, "state" => order.state.to_s.delete_prefix("STORE_ORDER_STATE_").downcase,
      "lines" => order.lines.map { TillPresenter.line(it) }, **amounts(order), "asap" => order.asap,
      "order" => order.order_id, "cancelled_by" => order.cancelled_by.presence&.downcase, "url" => StoreLinks.order(order.code),
      **times.transform_values { it&.seconds } }
  end

  def amounts(order)
    { "total" => order.total.amount_minor, "discount" => order.discount&.amount_minor.to_i,
      "refunded" => order.refunded.amount_minor, "currency" => order.total.currency.downcase }
  end
  private_class_method :amounts
end
