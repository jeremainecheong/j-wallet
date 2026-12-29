# frozen_string_literal: true

require_relative "grpc_support"
require_relative "order_proto"
require_relative "product_proto"

module Jwallet
  module Core
    # gRPC transport for the till.
    class TillService < Jwallet::Core::V1::TillService::Service
      include GrpcSupport
      include OrderProto

      def initialize(db: Core.db)
        super()
        @db = db
      end

      def get_till(request, _call)
        handle { till(request.merchant_id) }
      end

      def set_till_tips(request, _call)
        handle do
          Till.set_tips(@db, merchant_id: request.merchant_id, tips: request.tips)
          till(request.merchant_id)
        end
      end

      def save_till_item(request, _call)
        handle do
          id = request.id.empty? ? nil : request.id
          item(Catalog.save(@db, merchant_id: request.merchant_id, id:, name: request.name, price: request.price_minor,
                                 count: request.stock && count(request.stock), **ProductProto.given(request)))
        end
      end

      def archive_till_item(request, _call)
        handle { item(Catalog.archive(@db, merchant_id: request.merchant_id, id: request.id)) }
      end

      def set_till_item_stock(request, _call)
        handle do
          raise ArgumentError, "stock is required" unless request.stock

          item(Catalog.count(@db, merchant_id: request.merchant_id, id: request.id, **count(request.stock)))
        end
      end

      def add_product_photo(request, _call)
        handle do
          V1::AddProductPhotoResponse.new(photo_id: Catalog::Photos.add(@db, merchant_id: request.merchant_id,
                                                                             bytes: request.image))
        end
      end

      def get_product_photo(request, _call)
        handle do
          photo = Catalog::Photos.find!(@db, request.id)
          V1::GetProductPhotoResponse.new(type: photo[:type], image: photo[:bytes])
        end
      end

      def create_till_sale(request, _call)
        handle do
          lines = request.lines.map do |line|
            { item_id: line.item_id, name: line.name, price: line.price_minor, quantity: line.quantity,
              choices: line.choices.to_a }
          end
          taken_by = request.user_id.empty? ? nil : request.user_id
          id = Till::Sales.create(@db, **idempotency(request), merchant_id: request.merchant_id, lines:, taken_by:,
                                                               subtotal: request.subtotal_minor)
          own(Till::Sales.find!(@db, merchant_id: request.merchant_id, id:))
        end
      end

      def get_till_sale(request, _call)
        handle { own(Till::Sales.find!(@db, merchant_id: request.merchant_id, id: request.id)) }
      end

      def list_till_sales(request, _call)
        handle do
          sales, has_more = Till::Sales.list(@db, merchant_id: request.merchant_id, limit: request.limit,
                                                  starting_after: request.starting_after)
          names = Accounts::Users.names(@db, sales.filter_map { it[:taken_by] }.uniq)
          V1::ListTillSalesResponse.new(sales: sales.map { own(it, names) }, has_more:)
        end
      end

      def cancel_till_sale(request, _call)
        handle { own(Till::Sales.cancel(@db, merchant_id: request.merchant_id, id: request.id)) }
      end

      def get_till_day(request, _call)
        handle do
          raise ArgumentError, "from and to are required" unless request.from && request.to

          day(Till::Day.summary(@db, merchant_id: request.merchant_id, from: time(request.from), to: time(request.to)))
        end
      end

      def resolve_till_sale(request, _call)
        handle do
          sale = Till::Sales.resolve(@db, code: request.code)
          paid = Till::Sales.status(sale) == "PAID"
          V1::TillSale.new(**facts(sale), merchant_name: Merchants.find!(@db, sale[:merchant_id])[:name].to_s,
                                          confirmation: paid ? sale[:confirmation] : "")
        end
      end

      def open_till_order(request, _call)
        handle do
          order = Till::Sales.open_order(@db, code: request.code, tip: request.tip_minor, total: request.total_minor)
          V1::OpenTillOrderResponse.new(order: order_proto(Orders.to_h(order)))
        end
      end

      private

      def till(merchant_id)
        till = Till.open(@db, merchant_id:)
        V1::Till.new(merchant_name: till[:merchant_name], currency: Till::CURRENCY, tips: till[:tips],
                     items: till[:items].map { item(it) })
      end

      def item(row) = ProductProto.build(row)
      def count(stock) = { count: stock.has_count? ? stock.count : nil, seen: stock.has_seen? ? stock.seen : nil }

      # The merchant's own view: with the number the customer will show, and who rang it up.
      def own(sale, names = Accounts::Users.names(@db, [sale[:taken_by]].compact))
        V1::TillSale.new(**facts(sale), confirmation: sale[:confirmation], refunded: price(sale[:refunded], sale[:currency]),
                                        taken_by: names[sale[:taken_by]].to_s)
      end

      def facts(sale)
        currency = sale[:currency]
        tip = Till::Sales.tip(sale)
        {
          id: sale[:id], code: sale[:code], merchant_id: sale[:merchant_id], status: :"TILL_SALE_STATUS_#{Till::Sales.status(sale)}",
          lines: sale[:lines].map { |line| line(line, currency) }, subtotal: price(sale[:subtotal], currency),
          tip: tip && price(tip, currency), total: price(sale[:subtotal] + tip.to_i, currency), tips: sale[:tips],
          order_id: sale[:order_id].to_s, created_at: moment(sale[:created_at]), expires_at: moment(sale[:expires_at]),
          paid_at: moment(sale[:paid_at]), paid_with: sale[:paid_with].to_s, **reward(sale)
        }.compact
      end

      def reward(sale)
        reward = sale[:reward] or return {}
        { reward_used: price(reward[:used], sale[:currency]), reward_earned: price(reward[:earned], sale[:currency]),
          stamps_earned: reward[:stamps] }
      end

      def day(day)
        names = Accounts::Users.names(@db, day[:people].filter_map { it[:id] })
        totals = %i[taken tips rewards refunded fees from_balance from_card].to_h { [it, price(day[it])] }
        items = day[:items].map { V1::TillDay::Item.new(**it, amount: price(it[:amount])) }
        people = day[:people].map do |person|
          V1::TillDay::Person.new(name: names[person[:id]].to_s, sales: person[:sales], amount: price(person[:amount]),
                                  tips: price(person[:tips]))
        end
        V1::TillDay.new(sales: day[:sales], hours: day[:hours], items:, people:, **totals)
      end

      def line(line, currency)
        V1::TillLine.new(name: line["name"], price: price(line["price"], currency), quantity: line["quantity"],
                         detail: line["detail"].to_s)
      end

      def price(amount, currency = Till::CURRENCY) = V1::Money.new(amount_minor: amount, currency:)
      def time(stamp) = Time.at(stamp.seconds, stamp.nanos, :nsec)
      def moment(time) = time && Google::Protobuf::Timestamp.new(seconds: time.to_i, nanos: time.nsec)
    end
  end
end
