# frozen_string_literal: true

require_relative "grpc_support"
require_relative "order_proto"
require_relative "tax_proto"

module Jwallet
  module Core
    # gRPC transport for the till.
    class TillService < Jwallet::Core::V1::TillService::Service
      include GrpcSupport
      include OrderProto
      include TaxProto

      def initialize(db: Core.db)
        super()
        @db = db
      end

      def list_till_registers(request, _call)
        handle do
          registers = Till::Registers.list(@db, merchant_id: request.merchant_id)
          V1::ListTillRegistersResponse.new(registers: registers.map { register(it) })
        end
      end

      def save_till_register(request, _call)
        handle do
          register(Till::Registers.save(@db, merchant_id: request.merchant_id, id: given(request.id), name: request.name,
                                             location_id: given(request.location_id)))
        end
      end

      def close_till_register(request, _call)
        handle { register(Till::Registers.close(@db, merchant_id: request.merchant_id, id: request.id)) }
      end

      def get_till(request, _call)
        handle { till(request.merchant_id, **place(request.place)) }
      end

      def sign_in_till(request, _call)
        handle do
          who, token = Till::Place.sign_in(@db, merchant_id: request.merchant_id, id: request.person_id, pin: request.pin,
                                                register_id: given(request.register_id))
          V1::SignInTillResponse.new(person: person(who), token:)
        end
      end

      def sign_out_till(request, _call)
        handle do
          Staff.sign_out(@db, token: request.staff_token)
          V1::SignOutTillResponse.new
        end
      end

      def clock_till(request, _call)
        handle do
          shift = Till::Place.clock(@db, merchant_id: request.merchant_id, working: request.working, **place(request.place))
          V1::ClockTillResponse.new(started_at: moment(shift&.fetch(:started_at)), ended_at: moment(shift&.fetch(:ended_at)))
        end
      end

      def get_till_people(request, _call)
        handle do
          from, to = range(request)
          people = Till::People.summary(@db, merchant_id: request.merchant_id, from:, to:,
                                             location_id: given(request.location_id))
          sellers = sellers(people.map { it.slice(:staff_id, :taken_by) })
          V1::GetTillPeopleResponse.new(people: people.map { person_summary(it, sellers) })
        end
      end

      def set_till_tips(request, _call)
        handle do
          Till.set_tips(@db, merchant_id: request.merchant_id, tips: request.tips)
          till(request.merchant_id)
        end
      end

      def save_till_item(request, _call)
        handle do
          item(Till.save_item(@db, merchant_id: request.merchant_id, id: given(request.id), name: request.name,
                                   price: request.price_minor, tax_rate_id: given(request.tax_rate_id)))
        end
      end

      def archive_till_item(request, _call)
        handle { item(Till.archive_item(@db, merchant_id: request.merchant_id, id: request.id)) }
      end

      def create_till_sale(request, _call)
        handle do
          lines = request.lines.map { { item_id: it.item_id, name: it.name, price: it.price_minor, quantity: it.quantity } }
          id = Till::Sales.create(@db, **idempotency(request), merchant_id: request.merchant_id, lines:,
                                                               taken_by: given(request.user_id), at: place(request.place),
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
          sellers = sellers(sales.map { it.slice(:staff_id, :taken_by) })
          V1::ListTillSalesResponse.new(sales: sales.map { own(it, sellers) }, has_more:)
        end
      end

      def cancel_till_sale(request, _call)
        handle { own(Till::Sales.cancel(@db, merchant_id: request.merchant_id, id: request.id)) }
      end

      def get_till_day(request, _call)
        handle do
          from, to = range(request)
          day(Till::Day.summary(@db, merchant_id: request.merchant_id, from:, to:))
        end
      end

      def resolve_till_sale(request, _call)
        handle do
          sale = Till::Sales.resolve(@db, code: request.code)
          paid = Till::Sales.status(sale) == "PAID"
          merchant = Merchants.find!(@db, sale[:merchant_id])
          V1::TillSale.new(**facts(sale), merchant_name: merchant[:name].to_s, tax_number: merchant[:tax_number],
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

      def till(merchant_id, **place)
        till = Till.open(@db, merchant_id:)
        now = Till::Place.look(@db, merchant_id:, **place)
        V1::Till.new(merchant_name: till[:merchant_name], currency: Till::CURRENCY, tips: till[:tips],
                     items: till[:items].map { item(it) }, registers: now[:registers].map { register(it) },
                     register_id: now[:register]&.fetch(:id).to_s, staff: now[:staff].map { person(it) },
                     person: now[:person] && person(now[:person]), clock: now[:clock],
                     tax: tax_settings(till[:tax]))
      end

      def place(place) = place ? { register_id: given(place.register_id), staff_token: given(place.staff_token) } : {}
      def person(row) = V1::TillPerson.new(**row.slice(:id, :name), working_since: moment(row[:working_since]))
      def range(request) = [time!(request.from, "from"), time!(request.to, "to")]

      def person_summary(person, sellers)
        amounts = person.slice(:amount, :refunded, :tips, :tips_due).transform_values { price(it) }
        name = sellers[person.slice(:staff_id, :taken_by)].to_s
        V1::GetTillPeopleResponse::Person.new(staff_id: person[:staff_id].to_s, name:, **amounts,
                                              **person.slice(:sales, :seconds, :working))
      end

      def register(row)
        V1::TillRegister.new(id: row[:id], name: row[:name], location_id: row[:location_id].to_s,
                             location_name: row[:location_name].to_s)
      end

      # What the shop calls whoever sold: [staff_id, user_id] => name.
      def sellers(rows)
        staff = Staff.names(@db, rows.filter_map { it[:staff_id] }.uniq)
        users = Accounts::Users.names(@db, rows.filter_map { it[:taken_by] }.uniq)
        rows.to_h { [it, staff[it[:staff_id]] || users[it[:taken_by]]] }
      end

      def item(row)
        V1::TillItem.new(id: row[:id], name: row[:name], price: price(row[:price], row[:currency]),
                         archived: !row[:archived_at].nil?,
                         tax_rate_id: row[:untaxed] ? ::Tax::UNTAXED : row[:tax_rate_id].to_s)
      end

      # The merchant's own view: with the number the customer will show, and who rang it up.
      def own(sale, sellers = sellers([sale.slice(:staff_id, :taken_by)]))
        V1::TillSale.new(**facts(sale), confirmation: sale[:confirmation], refunded: price(sale[:refunded], sale[:currency]),
                                        register_name: sale[:register_name].to_s,
                                        taken_by: sellers[sale.slice(:staff_id, :taken_by)].to_s)
      end

      def facts(sale)
        currency = sale[:currency]
        tip = Till::Sales.tip(sale)
        {
          id: sale[:id], code: sale[:code], merchant_id: sale[:merchant_id], status: :"TILL_SALE_STATUS_#{Till::Sales.status(sale)}",
          lines: sale[:lines].map { |line| line(line, currency) }, subtotal: price(sale[:subtotal], currency),
          tip: tip && price(tip, currency), total: price(sale[:order_amount] || sale[:subtotal], currency), tips: sale[:tips],
          order_id: sale[:order_id].to_s, created_at: moment(sale[:created_at]), expires_at: moment(sale[:expires_at]),
          paid_at: moment(sale[:paid_at]), paid_with: sale[:paid_with].to_s,
          location_name: sale[:location_name].to_s, location_address: sale[:location_address].to_s,
          **taxes(sale), **discount(sale), **reward(sale)
        }.compact
      end

      def discount(sale)
        return {} unless sale[:order_discount].to_i.positive?

        { discount_code: sale[:discount_code], discount: price(sale[:order_discount], sale[:currency]) }
      end

      def taxes(sale) = { taxes: tax_amounts(::Till::Sales.taxes(sale)), tax_added: ::Till::Sales.tax_added?(sale) }

      def reward(sale)
        reward = sale[:reward] or return {}
        { reward_used: price(reward[:used], sale[:currency]), reward_earned: price(reward[:earned], sale[:currency]),
          stamps_earned: reward[:stamps] }
      end

      def day(day)
        sellers = sellers(day[:people].map { it.slice(:staff_id, :taken_by) })
        totals = %i[taken discounts tips rewards refunded fees from_balance from_card].to_h { [it, price(day[it])] }
        items = day[:items].map { V1::TillDay::Item.new(**it, amount: price(it[:amount])) }
        people = day[:people].map do |person|
          V1::TillDay::Person.new(name: sellers[person.slice(:staff_id, :taken_by)].to_s, sales: person[:sales],
                                  amount: price(person[:amount]), tips: price(person[:tips]))
        end
        V1::TillDay.new(sales: day[:sales], hours: day[:hours], items:, people:, **totals)
      end

      def line(line, currency)
        V1::TillLine.new(name: line["name"], price: price(line["price"], currency), quantity: line["quantity"])
      end

      def given(text) = text.empty? ? nil : text
      def price(amount, currency = Till::CURRENCY) = V1::Money.new(amount_minor: amount, currency:)
    end
  end
end
