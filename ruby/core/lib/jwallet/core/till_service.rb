# frozen_string_literal: true

require_relative "grpc_support"
require_relative "order_proto"
require_relative "product_calls"
require_relative "till_proto"

module Jwallet
  module Core
    # gRPC transport for the till.
    class TillService < Jwallet::Core::V1::TillService::Service
      include GrpcSupport
      include OrderProto
      include ProductCalls
      include TillProto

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
          who, token = Till::Place.sign_in(@db, **asked(request), id: request.person_id, pin: request.pin,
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
          people = Till::People.summary(@db, **asked(request), from:, to:,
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

      def create_till_sale(request, _call)
        handle do
          lines = request.lines.map do |line|
            { item_id: line.item_id, name: line.name, price: line.price_minor, quantity: line.quantity,
              choices: line.choices.to_a }
          end
          id = Till::Sales.create(@db, **idempotency(request), merchant_id: request.merchant_id, lines:,
                                                               taken_by: given(request.user_id), at: place(request.place),
                                                               subtotal: request.subtotal_minor)
          own(Till::Sales.find!(@db, merchant_id: request.merchant_id, id:))
        end
      end

      def get_till_sale(request, _call)
        handle { own(Till::Sales.find!(@db, **asked(request), id: request.id)) }
      end

      def list_till_sales(request, _call)
        handle do
          sales, has_more = Till::Sales.list(@db, **asked(request), limit: request.limit,
                                                                    starting_after: request.starting_after)
          sellers = sellers(sales.map { it.slice(:staff_id, :taken_by) })
          V1::ListTillSalesResponse.new(sales: sales.map { own(it, sellers) }, has_more:)
        end
      end

      def cancel_till_sale(request, _call)
        handle { own(Till::Sales.cancel(@db, **asked(request), id: request.id)) }
      end

      def get_till_day(request, _call)
        handle do
          from, to = range(request)
          day(Till::Day.summary(@db, **asked(request), from:, to:, register_id: given(request.register_id),
                                                       location_id: given(request.location_id)))
        end
      end

      def get_open_till_day(request, _call)
        handle { closing(Till::Closings.so_far(@db, merchant_id: request.merchant_id, **place(request.place))) }
      end

      def close_till_day(request, _call)
        handle do
          closing(Till::Closings.create(@db, id: request.id, merchant_id: request.merchant_id, closed_by: given(request.user_id),
                                             at: place(request.place)))
        end
      end

      def get_till_closing(request, _call)
        handle { closing(Till::Closings.find!(@db, **asked(request), id: request.id)) }
      end

      def list_till_closings(request, _call)
        handle do
          rows, has_more = Till::Closings.list(@db, **asked(request), limit: request.limit,
                                                                      register_id: given(request.register_id),
                                                                      location_id: given(request.location_id),
                                                                      starting_after: request.starting_after)
          closers = sellers(rows.map { closer(it) })
          V1::ListTillClosingsResponse.new(closings: rows.map { closing(it, closers) }, has_more:)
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

      def place(place)
        return {} unless place

        { register_id: given(place.register_id), staff_token: given(place.staff_token), within: within(place.within) }
      end

      def asked(request) = { merchant_id: request.merchant_id, within: within(request.within) }
      def range(request) = [time!(request.from, "from"), time!(request.to, "to")]

      def given(text) = text.empty? ? nil : text
    end
  end
end
