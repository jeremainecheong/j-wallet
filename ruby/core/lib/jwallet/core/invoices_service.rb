# frozen_string_literal: true

require_relative "grpc_support"
require_relative "order_proto"

module Jwallet
  module Core
    # gRPC transport for the invoices and quotes shops send their customers.
    class InvoicesService < Jwallet::Core::V1::InvoicesService::Service
      include GrpcSupport
      include OrderProto

      KINDS = { INVOICE_KIND_INVOICE: "INVOICE", INVOICE_KIND_QUOTE: "QUOTE" }.freeze
      TEXTS = %i[customer_name customer_email customer_address note answered_by].freeze
      TIMES = %i[created_at sent_at viewed_at paid_at cancelled_at answered_at next_reminder_at reminded_at].freeze

      def initialize(db: Core.db)
        super()
        @db = db
      end

      def create_invoice(request, _call)
        handle do
          kind = KINDS.fetch(request.kind) { raise ArgumentError, "kind is required" }
          merchant_id = request.merchant_id
          id = ::Invoices.create(@db, **idempotency(request), merchant_id:, kind:, fields: fields(request.draft),
                                                              created_by: presence(request.created_by))
          own(::Invoices.find!(@db, merchant_id:, id:))
        end
      end

      def get_invoice(request, _call) = handle { own(::Invoices.find!(@db, **which(request))) }

      def list_invoices(request, _call)
        handle do
          rows, has_more = ::Invoices.list(@db, merchant_id: request.merchant_id, kind: KINDS.fetch(request.kind, "INVOICE"),
                                                filter: presence(request.filter) || "all", search: request.search,
                                                limit: request.limit, starting_after: request.starting_after)
          V1::ListInvoicesResponse.new(invoices: rows.map { invoice(it) }, has_more:)
        end
      end

      def get_invoice_summary(request, _call)
        handle do
          facts = ::Invoices.summary(@db, merchant_id: request.merchant_id).flat_map do |name, sum|
            [[:"#{name}_count", sum[:count]], [name, V1::Money.new(amount_minor: sum[:amount], currency: ::Invoices::CURRENCY)]]
          end
          V1::InvoiceSummary.new(**facts.to_h)
        end
      end

      def update_invoice(request, _call)
        handle { own(::Invoices.update(@db, **which(request), fields: fields(request.draft))) }
      end

      def discard_invoice(request, _call)
        handle do
          ::Invoices.discard(@db, **which(request))
          V1::DiscardInvoiceResponse.new
        end
      end

      def send_invoice(request, _call)
        handle { own(::Invoices.send_out(@db, **which(request), email: !request.without_email)) }
      end

      def cancel_invoice(request, _call) = handle { own(::Invoices.cancel(@db, **which(request))) }

      def reschedule_invoice(request, _call)
        handle do
          changes = %i[due_on remind].to_h do |name|
            [name, request.public_send(:"has_#{name}?") ? request.public_send(name) : nil]
          end
          own(::Invoices.reschedule(@db, **which(request), **changes))
        end
      end

      def remind_invoice(request, _call) = handle { own(::Invoices::Reminders.send_now(@db, **which(request))) }

      def record_invoice_payment(request, _call)
        handle do
          payment = { amount: request.amount_minor, method: request["method"], paid_on: presence(request.paid_on),
                      recorded_by: presence(request.recorded_by) }
          own(::Invoices::Elsewhere.record(@db, **idempotency(request), **which(request), **payment))
        end
      end

      def remove_invoice_payment(request, _call)
        handle { own(::Invoices::Elsewhere.remove(@db, **which(request), payment_id: request.payment_id)) }
      end

      def get_invoice_settings(request, _call)
        handle { settings(::Invoices.settings(@db, merchant_id: request.merchant_id)) }
      end

      def set_invoice_settings(request, _call)
        handle do
          given = request.settings or raise ArgumentError, "settings are required"
          values = { address: given.address, note: given.note, due_days: given.due_days, remind: given.remind }
          settings(::Invoices.save_settings(@db, merchant_id: request.merchant_id, **values))
        end
      end

      def resolve_invoice(request, _call) = handle { shown(::Invoices::Customer.resolve(@db, code: request.code)) }

      def open_invoice_order(request, _call)
        handle do
          order = ::Invoices::Customer.open_order(@db, code: request.code, amount: request.amount_minor)
          V1::OpenInvoiceOrderResponse.new(order: order_proto(Orders.to_h(order)))
        end
      end

      def accept_quote(request, _call)
        handle { shown(::Invoices::Customer.accept(@db, code: request.code, name: request.name)) }
      end

      def decline_quote(request, _call) = handle { shown(::Invoices::Customer.decline(@db, code: request.code)) }

      def run_invoice_reminders(_request, _call)
        handle { V1::RunInvoiceRemindersResponse.new(count: ::Invoices::Reminders.run(@db)) }
      end

      private

      def which(request) = { merchant_id: request.merchant_id, id: request.id }
      def presence(text) = text.empty? ? nil : text

      def fields(draft)
        raise ArgumentError, "draft is required" unless draft

        lines = draft.lines.map do |line|
          { name: line.name, quantity: line.quantity, price: line.price_minor, tax_rate_id: presence(line.tax_rate_id) }
        end
        { lines:, deposit: draft.deposit_minor,
          **%i[customer_name customer_email customer_address note part_payments due_on due_days remind]
            .to_h { [it, draft.public_send(it)] } }
      end

      def settings(row) = V1::InvoiceSettings.new(**row.slice(:address, :note, :due_days, :remind), today: row[:today].iso8601)

      # As its shop sees it.
      def own(row)
        V1::InvoiceResponse.new(invoice: invoice(row, **::Invoices.counterpart(@db, row)))
      end

      # As its customer sees it: with the shop, and without what is only the shop's business.
      def shown(row)
        merchant = Merchants.find!(@db, row[:merchant_id])
        paying = ::Invoices.status(row) == "PAYING" ? row[:order_id] : ""
        seen = invoice(row, merchant_name: merchant[:name], merchant_tax_number: merchant[:tax_number].to_s,
                            merchant_address: ::Invoices.settings(@db, merchant_id: merchant[:id])[:address],
                            paying_order_id: paying, minimum_minor: ::Invoices::MIN_AMOUNT,
                            payable: ::Invoices.payable?(@db, merchant), **::Invoices.counterpart(@db, row))
        %i[next_reminder_at reminded_at viewed_at].each { seen.public_send(:"clear_#{it}") }
        seen.reminders = 0
        V1::InvoiceResponse.new(invoice: seen)
      end

      def invoice(row, **more)
        V1::Invoice.new(
          **row.slice(:id, :merchant_id, :code, :currency, :tax_inclusive, :part_payments, :remind, :reminders, *TEXTS),
          kind: :"INVOICE_KIND_#{row[:kind]}", status: :"INVOICE_STATUS_#{::Invoices.status(row)}", number: row[:number].to_s,
          lines: row[:lines].map { line(it) }, taxes: row[:taxes].map { tax(it) }, **amounts(row),
          issued_on: row[:issued_on].to_s, due_on: row[:due_on].to_s, due_days: row[:due_days].to_i, payments: payments(row),
          **TIMES.to_h { [it, row[it] && Google::Protobuf::Timestamp.new(seconds: row[it].to_i)] }, **more
        )
      end

      def amounts(row)
        { subtotal_minor: row[:subtotal], tax_minor: row[:tax], total_minor: row[:total], deposit_minor: row[:deposit].to_i,
          paid_minor: InvoiceBalance.collected(row), remaining_minor: InvoiceBalance.remaining(row),
          due_now_minor: ::Invoices.due_now(row), refunded_minor: row[:refunded] }
      end

      def line(line)
        V1::InvoiceLine.new(name: line["name"], quantity: line["quantity"], price_minor: line["price"],
                            tax_rate_id: line["tax_rate_id"].to_s, listed_minor: line["listed"], amount_minor: line["amount"],
                            tax_minor: line["tax"])
      end

      def tax(tax) = V1::TaxAmount.new(name: tax["name"], percent_ppm: tax["percent_ppm"], amount_minor: tax["amount"])

      def payments(row)
        online = row[:orders].map do |order|
          V1::InvoicePayment.new(id: order[:id], amount_minor: order[:amount], method: order[:method].to_s,
                                 paid_at: order[:at].utc.iso8601, refunded_minor: order[:refunded])
        end
        by_hand = row[:elsewhere].map do |record|
          V1::InvoicePayment.new(id: record[:id], amount_minor: record[:amount], method: record[:method],
                                 paid_at: record[:paid_on].iso8601, by_hand: true)
        end
        (online + by_hand).sort_by(&:paid_at)
      end
    end
  end
end
