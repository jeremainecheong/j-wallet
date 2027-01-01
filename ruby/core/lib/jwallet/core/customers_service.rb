# frozen_string_literal: true

require_relative "grpc_support"

module Jwallet
  module Core
    # gRPC transport for the customers pack.
    class CustomersService < Jwallet::Core::V1::CustomersService::Service
      include GrpcSupport

      def initialize(db: Core.db)
        super()
        @db = db
      end

      def list_customers(request, _call)
        answer do
          complete = ::Customers.sync(@db, merchant_id: request.merchant_id)
          found = ::Customers.list(@db, merchant_id: request.merchant_id, group: given(request.group), sort: given(request.sort),
                                        query: given(request.query), contacts: request.with_contacts, offset: request.offset,
                                        limit: request.limit.zero? ? 25 : request.limit)
          V1::ListCustomersResponse.new(
            customers: found[:people].map { customer(it) }, groups: groups(found[:groups]), complete:,
            first_visits: first_visits(found[:newcomers]),
            weeks: found[:weeks].map { |week| V1::CustomerWeek.new(**week, starts_on: week[:starts_on].iso8601) },
            **found.slice(:has_more, :total, :lapsed_days, :month)
          )
        end
      end

      def get_customer(request, _call)
        answer do
          ::Customers.sync(@db, merchant_id: request.merchant_id)
          found = ::Customers.find(@db, merchant_id: request.merchant_id, customer_id: request.id,
                                        contacts: request.with_contacts)
          V1::GetCustomerResponse.new(customer: customer(found[:person]), lapsed_days: found[:lapsed_days],
                                      visits: found[:visits].map { visit(it) }, notes: found[:notes].map { note(it) },
                                      messages: found[:messages].map { message(it) })
        end
      end

      def set_lapsed_days(request, _call)
        answer do
          ::Customers.set_lapsed_days(@db, merchant_id: request.merchant_id, days: request.days)
          V1::SetLapsedDaysResponse.new
        end
      end

      def add_customer_note(request, _call)
        answer do
          note(::Customers.add_note(@db, merchant_id: request.merchant_id, customer_id: request.customer_id,
                                         written_by: request.user_id, body: request.body))
        end
      end

      def remove_customer_note(request, _call)
        answer do
          ::Customers.remove_note(@db, merchant_id: request.merchant_id, note_id: request.note_id)
          V1::RemoveCustomerNoteResponse.new
        end
      end

      def list_campaigns(request, _call)
        answer do
          ::Customers.sync(@db, merchant_id: request.merchant_id)
          found = ::Customers.campaigns(@db, request.merchant_id)
          V1::ListCampaignsResponse.new(campaigns: found[:campaigns].map { campaign(it, found[:currency]) },
                                        groups: groups(found[:groups]), lapsed_days: found[:lapsed_days])
        end
      end

      def send_customer_message(request, _call)
        answer do
          id = ::Customers.send_message(@db, **idempotency(request), merchant_id: request.merchant_id, audience: request.audience,
                                                                     customer_id: given(request.customer_id), **words(request))
          V1::SendCustomerMessageResponse.new(campaign_id: id)
        end
      end

      def set_automatic_message(request, _call)
        answer do
          id = ::Customers.set_automatic(@db, actor: request.actor, merchant_id: request.merchant_id, audience: request.audience,
                                              after_visits: request.after_visits.nonzero?,
                                              after_days: request.after_days.nonzero?, **words(request))
          V1::SetAutomaticMessageResponse.new(campaign_id: id)
        end
      end

      def stop_automatic_message(request, _call)
        answer do
          ::Customers.stop_automatic(@db, merchant_id: request.merchant_id, audience: request.audience)
          V1::StopAutomaticMessageResponse.new
        end
      end

      def run_customer_messages(request, _call)
        answer do
          done = ::Customers.run(@db, after: given(request.after_merchant_id))
          V1::RunCustomerMessagesResponse.new(sent: done[:sent], next_merchant_id: done[:next_merchant_id].to_s)
        end
      end

      def get_shop_consent(request, _call)
        answer { consent(::Customers.standing(@db, buyer_id: request.buyer_id, order_id: request.order_id)) }
      end

      def list_shop_consents(request, _call)
        answer { V1::ListShopConsentsResponse.new(shops: ::Customers.shops_of(@db, request.buyer_id).map { consent(it) }) }
      end

      def set_shop_consent(request, _call)
        answer do
          consent(::Customers.choose(@db, merchant_id: given(request.merchant_id), order_id: given(request.order_id),
                                          **%w[buyer_id shared messages source].to_h { [it.to_sym, request[it]] }))
        end
      end

      def answer_by_stop_code(request, _call)
        answer { consent(::Customers.answer_by_code(@db, code: request.code, messages: request.messages)) }
      end

      private

      def answer(&)
        handle(&)
      rescue ::Customers::NotFound => e
        fail_with GRPC::NotFound, e.message, "resource_missing"
      end

      def given(text) = text.empty? ? nil : text

      def words(request)
        { title: request.title, body: request.body, payment_link_id: given(request.payment_link_id),
          shows_reward: request.shows_reward }
      end

      def customer(row)
        V1::Customer.new(name: row[:name].to_s, email: row[:email].to_s,
                         spent: V1::Money.new(amount_minor: row[:spent], currency: row[:currency]),
                         first_visit_at: timestamp(row[:first_visit_at]), last_visit_at: timestamp(row[:last_visit_at]),
                         **row.slice(:id, :code, :group, :visits, :shared, :messages, :reachable))
      end

      def groups(counts) = counts.map { |name, numbers| V1::CustomerGroup.new(name:, **numbers) }

      def first_visits(found)
        months = found[:months].map { |month| V1::FirstVisitMonth.new(**month, starts_on: month[:starts_on].iso8601) }
        V1::FirstVisits.new(**found, months:, reminder_after_days: found[:reminder_after_days].to_i)
      end

      def visit(row)
        V1::CustomerVisit.new(order_id: row[:order_id], at: timestamp(row[:at]), returned_minor: row[:returned],
                              paid: V1::Money.new(amount_minor: row[:paid], currency: row[:currency]),
                              reference: row[:reference], price_minor: row[:price], prepaid_minor: row[:prepaid],
                              refunded_minor: row[:refunded])
      end

      def note(row)
        V1::CustomerNote.new(**row.slice(:id, :body, :written_by), created_at: timestamp(row[:created_at]))
      end

      def message(row)
        V1::CustomerMessage.new(automatic: row[:kind] == "AUTOMATIC", sent_at: timestamp(row[:sent_at]),
                                **row.slice(:id, :title, :body, :followed))
      end

      def campaign(row, currency)
        V1::Campaign.new(automatic: row[:kind] == "AUTOMATIC", after_visits: row[:after_visits].to_i,
                         after_days: row[:after_days].to_i,
                         customer_id: row[:customer_id].to_s, payment_link_id: row[:payment_link_id].to_s,
                         created_at: timestamp(row[:created_at]), last_sent_at: timestamp(row[:last_sent_at]),
                         sales: V1::Money.new(amount_minor: row[:sales], currency:),
                         **row.slice(:id, :audience, :title, :body, :status, :sent, :came_back, :shows_reward))
      end

      def consent(found)
        V1::ShopConsent.new(**found.except("last_message_at").transform_keys(&:to_sym),
                            last_message_at: timestamp(found["last_message_at"]))
      end

      def timestamp(time) = time && Google::Protobuf::Timestamp.new(seconds: time.to_i, nanos: time.nsec)
    end
  end
end
