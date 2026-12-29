# frozen_string_literal: true

require_relative "grpc_support"
require_relative "product_proto"
require_relative "refund_proto"
require_relative "tax_proto"

module Jwallet
  module Core
    # gRPC transport for the online store.
    class StoreService < Jwallet::Core::V1::StoreService::Service
      include GrpcSupport
      include RefundProto
      include TaxProto

      SAVED = %i[slug published about address pickup_note photo_id location_id prep_minutes slot_minutes days_ahead].freeze
      CANCELLED = { "SHOP" => "Cancelled by the shop", "CUSTOMER" => "Cancelled by the customer" }.freeze

      def initialize(db: Core.db)
        super()
        @db = db
      end

      def get_store(request, _call)
        handle { store(::Store.find(@db, merchant_id: request.merchant_id)) }
      end

      def save_store(request, _call)
        handle do
          merchant_id = request.merchant_id
          fields = SAVED.select { request.public_send(:"has_#{it}?") }.to_h { [it, request.public_send(it)] }
          fields[:hours] = hours(request.hours) if request.hours
          fields[:closed_dates] = request.closed.dates.to_a if request.closed
          fields[:slot_limit] = (request.slot_limit if request.slot_limit.positive?) if request.has_slot_limit?
          Merchants.set_time_zone!(@db, merchant_id:, time_zone: request.time_zone) if request.has_time_zone?
          store(::Store.save(@db, merchant_id:, **fields))
        end
      end

      def pause_store(request, _call)
        handle { store(::Store.pause(@db, merchant_id: request.merchant_id, minutes: request.minutes)) }
      end

      def set_store_prep(request, _call)
        handle { store(::Store.prep(@db, merchant_id: request.merchant_id, minutes: request.minutes)) }
      end

      def resolve_store(request, _call)
        handle do
          found = ::Store.open!(@db, slug: request.slug)
          calendar = ::Store::Calendar.new(found, busy: ::Store::Pickups.busy(@db, found))
          days = calendar.days.map { V1::PickupDay.new(date: it.date.iso8601, times: it.slots.map { |time| moment(time) }) }
          closes = calendar.closes_at
          V1::StoreFront.new(store: store(found), address: ::Store.address(@db, found), days:,
                             items: Catalog.online(@db, found[:merchant_id]).map { ProductProto.build(it) },
                             closes_at: moment(closes), opens_at: closes ? nil : moment(calendar.opens_at),
                             tax: tax_settings(Tax.settings(@db, merchant_id: found[:merchant_id])),
                             soonest: ::Store.paused?(found) ? nil : moment(calendar.soonest))
        end
      end

      def place_store_order(request, _call)
        handle do
          lines = request.lines.map { { item_id: it.item_id, choices: it.choices.to_a, quantity: it.quantity } }
          buyer_id = request.buyer_id.empty? ? nil : request.buyer_id
          code = ::Store::Pickups.place(@db, **idempotency(request), slug: request.slug, lines:, buyer_id:,
                                                                     subtotal: request.subtotal_minor,
                                                                     pickup_at: request.pickup_at && time(request.pickup_at),
                                                                     customer: request.customer, note: request.note,
                                                                     email: request.email, follow_url: request.follow_url)
          followed(code)
        end
      end

      def resolve_store_order(request, _call)
        handle { followed(request.code) }
      end

      def list_store_queue(request, _call)
        handle do
          V1::ListStoreOrdersResponse.new(orders: ::Store::Pickups.queue(@db, merchant_id: request.merchant_id).map { order(it) })
        end
      end

      def list_closed_store_orders(request, _call)
        handle do
          orders, has_more = ::Store::Pickups.closed(@db, merchant_id: request.merchant_id, limit: request.limit,
                                                          starting_after: request.starting_after)
          V1::ListStoreOrdersResponse.new(orders: orders.map { order(it) }, has_more:)
        end
      end

      def move_store_order(request, _call)
        handle do
          stage = request.state.to_s.delete_prefix("STORE_ORDER_STATE_")
          order(::Store::Pickups.move(@db, merchant_id: request.merchant_id, id: request.id, stage:))
        end
      end

      def cancel_store_order(request, _call)
        handle do
          by = request.code.empty? ? "SHOP" : "CUSTOMER"
          find = lambda do
            next ::Store::Pickups.follow(@db, code: request.code) if by == "CUSTOMER"

            ::Store::Pickups.find!(@db, merchant_id: request.merchant_id, id: request.id)
          end
          found = find.call
          ::Store::Pickups.cancellable!(found, by:)
          refund_rest(found, reason: CANCELLED[by], **idempotency(request))
          ::Store::Pickups.cancel(@db, id: found[:id], by:)
          refunds = Refunds.for_order(@db, found[:order_id]).map { refund_proto(it) }
          V1::CancelStoreOrderResponse.new(order: order(find.call), refunds:)
        end
      end

      private

      # Whatever was not refunded before.
      def refund_rest(order, actor:, key:, reason:)
        order_id = order[:order_id]
        return if Refunds.totals_by_order(@db, [order_id]).fetch(order_id, 0) >= order[:amount]

        Refunds.create_for_order(@db, actor:, key:, order_id:, reason:,
                                      dispute_check: ->(payment_ids) { Disputes.refund_blocker(@db, payment_ids) })
      end

      def store(row)
        return V1::Store.new unless row

        ranges = row[:hours].flat_map { |day, open| open.map { |opens, closes| V1::OpeningHours.new(day:, opens:, closes:) } }
        V1::Store.new(merchant_name: row[:name].to_s, photo_id: row[:photo_id].to_s, location_id: row[:location_id].to_s,
                      hours: V1::StoreHours.new(ranges:), closed: V1::StoreDates.new(dates: row[:closed_dates]),
                      paused_until: ::Store.paused?(row) ? moment(row[:paused_until]) : nil,
                      **row.slice(:merchant_id, :slug, :published, :about, :address, :pickup_note, :prep_minutes, :slot_minutes,
                                  :slot_limit, :days_ahead, :time_zone))
      end

      def hours(given) = given.ranges.group_by(&:day).transform_values { |ranges| ranges.map { [it.opens, it.closes] } }

      # The customer's view, with what they need to find the shop.
      def followed(code)
        row = ::Store::Pickups.follow(@db, code:)
        shop = ::Store.find(@db, merchant_id: row[:merchant_id])
        order(row, merchant_name: shop[:name].to_s, store_slug: shop[:published] ? shop[:slug] : "",
                   address: ::Store.address(@db, shop), pickup_note: shop[:pickup_note], **shop.slice(:time_zone, :tax_number))
      end

      def order(row, **shop)
        price = ->(amount) { V1::Money.new(amount_minor: amount, currency: row[:currency]) }
        lines = row[:lines].map do |line|
          V1::TillLine.new(name: line["name"], price: price.call(line["price"]), quantity: line["quantity"],
                           detail: line["detail"].to_s)
        end
        times = %i[created_at paid_at started_at ready_at closed_at].to_h { [it, moment(row[it])] }
        V1::StoreOrder.new(lines:, total: price.call(row[:amount]), refunded: price.call(row[:refunded].to_i),
                           state: :"STORE_ORDER_STATE_#{::Store::Pickups.state(row)}",
                           ready_by: moment(::Store::Pickups.ready_by(row)),
                           taxes: tax_amounts(Catalog::Lines.taxes(row[:lines], off: row[:discount_amount])), tax_added: Catalog::Lines.tax_added?(row[:lines]),
                           cancelled_by: row[:cancelled_by].to_s, **times, **discount(row, price),
                           **row.slice(:id, :code, :merchant_id, :number, :customer, :note, :asap, :order_id), **shop)
      end

      def discount(row, price)
        row[:discount_amount].positive? ? { discount_code: row[:discount_code], discount: price.call(row[:discount_amount]) } : {}
      end

      def time(stamp) = Time.at(stamp.seconds)
      def moment(time) = time && Google::Protobuf::Timestamp.new(seconds: time.to_i, nanos: time.nsec)
    end
  end
end
