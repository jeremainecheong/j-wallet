# frozen_string_literal: true

require_relative "tax_proto"

module Jwallet
  module Core
    # The till's rows as protobuf messages. Needs @db, for people's names.
    module TillProto
      include TaxProto

      private

      def person(row) = V1::TillPerson.new(**row.slice(:id, :name), working_since: moment(row[:working_since]))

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
          **taxes(sale), **off(sale), **reward(sale)
        }.compact
      end

      # What a code took off, and what prepaid money covers.
      def off(sale)
        discount, prepaid = sale.values_at(:order_discount, :prepaid).map { it.to_i.positive? ? price(it, sale[:currency]) : nil }
        { discount:, discount_code: discount && sale[:discount_code], prepaid: }.compact
      end

      def taxes(sale) = { taxes: tax_amounts(::Till::Sales.taxes(sale)), tax_added: ::Till::Sales.tax_added?(sale) }

      def reward(sale)
        reward = sale[:reward] or return {}
        { reward_used: price(reward[:used], sale[:currency]), reward_earned: price(reward[:earned], sale[:currency]),
          stamps_earned: reward[:stamps] }
      end

      def day(day)
        sellers = sellers(day[:people].map { it.slice(:staff_id, :taken_by) })
        totals = %i[taken discounts tips rewards refunded fees from_balance from_card from_prepaid].to_h { [it, price(day[it])] }
        items = day[:items].map { V1::TillDay::Item.new(**it, amount: price(it[:amount])) }
        V1::TillDay.new(sales: day[:sales], hours: day[:hours], items:, people: people(day[:people], sellers), **totals)
      end

      def people(people, sellers)
        people.map do |person|
          V1::TillDay::Person.new(name: sellers[person.slice(:staff_id, :taken_by)].to_s, sales: person[:sales],
                                  amount: price(person[:amount]), tips: price(person[:tips]))
        end
      end

      # Whoever stood at the till, or else the account it was signed in with.
      def closer(row) = row[:staff_id] ? { staff_id: row[:staff_id] } : { taken_by: row[:closed_by] }

      def closing(row, names = nil)
        sold = row[:people] || []
        names ||= sellers([closer(row), *sold.map { it.slice(:staff_id, :taken_by) }])
        totals = %i[taken discounts tips rewards fees from_balance from_card from_prepaid refunded].to_h { [it, price(row[it])] }
        V1::TillClosing.new(
          **row.slice(:number, :sales, :refunds).compact, **totals,
          **row.slice(:id, :register_id, :register_name, :location_id, :location_name).transform_values(&:to_s),
          opened_at: moment(row[:opened_at]), closed_at: moment(row[:closed_at]), closed_by: names[closer(row)].to_s,
          taxes: tax_amounts(row[:taxes] || []), people: people(sold, names)
        )
      end

      def line(line, currency)
        V1::TillLine.new(name: line["name"], price: price(line["price"], currency), quantity: line["quantity"],
                         detail: line["detail"].to_s)
      end

      def price(amount, currency = ::Till::CURRENCY) = V1::Money.new(amount_minor: amount, currency:)
    end
  end
end
