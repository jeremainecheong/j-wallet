# frozen_string_literal: true

require_relative "grpc_support"
require_relative "order_proto"

module Jwallet
  module Core
    # gRPC transport for payment links.
    class PaymentLinksService < Jwallet::Core::V1::PaymentLinksService::Service
      include GrpcSupport
      include OrderProto

      PRICINGS = { PAYMENT_LINK_PRICING_FIXED: "FIXED", PAYMENT_LINK_PRICING_OPEN: "OPEN" }.freeze

      def initialize(db: Core.db)
        super()
        @db = db
      end

      def create_payment_link(request, _call)
        handle do
          pricing = PRICINGS.fetch(request.pricing) { raise ArgumentError, "pricing is required" }
          price = { pricing:, currency: request.currency, amount: request.amount_minor, minimum: request.minimum_minor,
                    suggested: request.suggested_minor }
          id = PaymentLinks.create(@db, **idempotency(request), **price, merchant_id: request.merchant_id, title: request.title,
                                                                         description: request.description,
                                                                         quantity: given(request, :quantity),
                                                                         return_url: request.return_url)
          V1::CreatePaymentLinkResponse.new(payment_link: own(PaymentLinks.find!(@db, merchant_id: request.merchant_id, id:)))
        end
      end

      def get_payment_link(request, _call)
        handle do
          link = PaymentLinks.find!(@db, merchant_id: request.merchant_id, id: request.id)
          V1::GetPaymentLinkResponse.new(payment_link: own(link))
        end
      end

      def list_payment_links(request, _call)
        handle do
          links, has_more = PaymentLinks.list(@db, merchant_id: request.merchant_id, limit: request.limit,
                                                   starting_after: request.starting_after)
          sales = PaymentLinks.sales(@db, links.map { it[:id] })
          V1::ListPaymentLinksResponse.new(payment_links: links.map { own(it, sales[it[:id]]) }, has_more:)
        end
      end

      def update_payment_link(request, _call)
        handle do
          changes = %i[title description active quantity].to_h { [it, given(request, it)] }
          link = PaymentLinks.update(@db, merchant_id: request.merchant_id, id: request.id, **changes)
          V1::UpdatePaymentLinkResponse.new(payment_link: own(link))
        end
      end

      def resolve_payment_link(request, _call)
        handle do
          link = PaymentLinks.find_by_code!(@db, request.code)
          merchant_name = Merchants.find!(@db, link[:merchant_id])[:name].to_s
          availability = :"PAYMENT_LINK_AVAILABILITY_#{PaymentLinks.availability(@db, link)}"
          V1::ResolvePaymentLinkResponse.new(payment_link: V1::PaymentLink.new(**facts(link), merchant_name:, availability:))
        end
      end

      def open_payment_link_order(request, _call)
        handle do
          order = PaymentLinks.open_order(@db, **idempotency(request), code: request.code, amount: request.amount_minor)
          V1::OpenPaymentLinkOrderResponse.new(order: order_proto(order))
        end
      end

      private

      # An optional field's value, or nil when the caller left it out.
      def given(request, field) = request.public_send(:"has_#{field}?") ? request.public_send(field) : nil

      # The merchant's own view, with what it has sold.
      def own(link, sold = PaymentLinks.sales(@db, [link[:id]])[link[:id]])
        V1::PaymentLink.new(**facts(link), sales: sold[:count], collected: price(link, sold[:amount]))
      end

      def facts(link)
        {
          id: link[:id], code: link[:code], merchant_id: link[:merchant_id], title: link[:title],
          description: link[:description], pricing: :"PAYMENT_LINK_PRICING_#{link[:pricing]}",
          amount: price(link, link[:amount]), minimum: price(link, link[:min_amount]),
          maximum: price(link, (PaymentLinks::MAX_CHOSEN_AMOUNT if link[:pricing] == "OPEN")),
          suggested: price(link, link[:suggested_amount]), quantity: link[:quantity], remaining: PaymentLinks.remaining(link),
          active: link[:status] == "ACTIVE", return_url: link[:return_url],
          created_at: Google::Protobuf::Timestamp.new(seconds: link[:created_at].to_i)
        }.compact
      end

      def price(link, amount) = amount && V1::Money.new(amount_minor: amount, currency: link[:currency])
    end
  end
end
