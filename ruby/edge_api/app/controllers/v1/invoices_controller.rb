# frozen_string_literal: true

module V1
  # Invoices and quotes; kind tells them apart.
  #
  #   POST /v1/invoices, GET /v1/invoices, GET /v1/invoices/:id
  #   POST /v1/invoices/:id           a draft: anything; once sent: due_on and remind
  #   POST /v1/invoices/:id/discard   a draft only
  #   POST /v1/invoices/:id/send, /cancel, /remind
  #   POST /v1/invoices/:id/payments  {amount, method, paid_on}: paid some other way
  #   POST /v1/invoices/:id/payments/:payment_id/remove
  #
  # core scopes every call to the authenticated merchant; another merchant's
  # invoice is reported as missing.
  class InvoicesController < BaseController
    self.write_permission = "payments.manage"

    KINDS = { "invoice" => :INVOICE_KIND_INVOICE, "quote" => :INVOICE_KIND_QUOTE }.freeze
    TEXTS = %i[customer_name customer_email customer_address note due_on].freeze
    AFTER_SENDING = %w[due_on remind].freeze
    METHODS = %w[cash bank_transfer cheque other].freeze
    MAX_LINES = 100

    def index
      page = paged do |cursor|
        request = V1::ListInvoicesRequest.new(merchant_id:, kind: kind_param, filter: params[:status].to_s,
                                              search: params[:search].to_s, **cursor)
        invoices.list_invoices(request, deadline:)
      end
      render_list(v1_invoices_path, page.invoices.map { InvoicePresenter.call(it) }, has_more: page.has_more)
    end

    def show = render_invoice(find)

    def create
      draft = written(V1::InvoiceDraft.new(**defaults))
      SharedDemo::Invoices.anonymous!(draft) if SharedDemo.on?
      request = V1::CreateInvoiceRequest.new(idempotency:, merchant_id:, kind: kind_param, draft:,
                                             created_by: @team_session&.user_id.to_s)
      render_invoice(invoices.create_invoice(request, deadline:).invoice)
    end

    # Only what is sent changes. lines replaces all lines.
    def update
      visitors_own! if SharedDemo.on?
      invoice = find
      return render_invoice(reschedule(invoice)) if invoice.status != :INVOICE_STATUS_DRAFT && only_schedule?

      draft = written(V1::InvoiceDraft.new(**InvoicePresenter.draft(invoice)))
      SharedDemo::Invoices.anonymous!(draft) if SharedDemo.on?
      render_invoice(invoices.update_invoice(V1::UpdateInvoiceRequest.new(**which, draft:), deadline:).invoice)
    end

    # Answers with the draft as it was.
    def discard
      visitors_own! if SharedDemo.on?
      draft = find
      invoices.discard_invoice(V1::DiscardInvoiceRequest.new(**which), deadline:)
      render_invoice(draft)
    end

    def deliver
      without_email = params.key?(:email) && !boolean_param(:email)
      without_email = visitors_own! if SharedDemo.on?
      render_invoice(invoices.send_invoice(V1::SendInvoiceRequest.new(**which, without_email:), deadline:).invoice)
    end

    def cancel
      visitors_own! if SharedDemo.on?
      render_invoice(invoices.cancel_invoice(V1::CancelInvoiceRequest.new(**which), deadline:).invoice)
    end

    def remind = render_invoice(invoices.remind_invoice(V1::RemindInvoiceRequest.new(**which), deadline:).invoice)

    def record_payment
      method = params[:method].to_s
      invalid!("method must be one of #{METHODS.join(', ')}", "method") unless METHODS.include?(method)
      request = V1::RecordInvoicePaymentRequest.new(idempotency:, **which, amount_minor: integer_param(:amount),
                                                    method: method.upcase, paid_on: params[:paid_on].to_s,
                                                    recorded_by: @team_session&.user_id.to_s)
      render_invoice(invoices.record_invoice_payment(request, deadline:).invoice)
    end

    def remove_payment
      request = V1::RemoveInvoicePaymentRequest.new(**which, payment_id: params[:payment_id].to_s)
      render_invoice(invoices.remove_invoice_payment(request, deadline:).invoice)
    end

    private

    def invoices = CoreClient.invoices
    def deadline = CoreClient.deadline
    def which = { merchant_id:, id: params[:id].to_s }
    def find = invoices.get_invoice(V1::GetInvoiceRequest.new(**which), deadline:).invoice
    def render_invoice(invoice) = render_resource(InvoicePresenter.call(invoice))

    # What a new one starts with, as the shop set it up.
    def defaults
      settings = invoices.get_invoice_settings(V1::GetInvoiceSettingsRequest.new(merchant_id:), deadline:)
      { note: settings.note, due_days: settings.due_days, remind: settings.remind }
    end

    # The draft with whatever was sent put over it.
    def written(draft)
      TEXTS.each { |name| draft[name.to_s] = params[name].to_s if params.key?(name) }
      %i[part_payments remind].each { |name| draft[name.to_s] = boolean_param(name) if params.key?(name) }
      draft.deposit_minor = integer_param(:deposit, required: false) || 0 if params.key?(:deposit)
      draft.due_days = small_integer(:due_days) if params.key?(:due_days)
      draft.lines.replace(lines_param) if params.key?(:lines)
      draft
    end

    def lines_param
      lines = params[:lines]
      # A form sends lines[0][name], which arrives as a hash of positions.
      lines = lines.values if lines.is_a?(ActionController::Parameters)
      fits = lines.is_a?(Array) && lines.size <= MAX_LINES && lines.all?(ActionController::Parameters)
      invalid!("lines must be a list of at most #{MAX_LINES} lines", "lines") unless fits
      lines.map { line(it) }
    end

    def line(line)
      price = Integer(line[:price].to_s, 10, exception: false)
      invalid!("lines must each have a price in whole cents", "lines") unless price&.between?(INT64_MIN, INT64_MAX)
      V1::InvoiceLine.new(name: line[:name].to_s, quantity: (line[:quantity].presence || 1).to_s, price_minor: price,
                          tax_rate_id: line[:tax_rate].to_s)
    end

    def only_schedule? = (request.request_parameters.keys - AFTER_SENDING).empty?

    def reschedule(invoice)
      changes = {}
      changes[:due_on] = params[:due_on].to_s if params.key?(:due_on)
      changes[:remind] = boolean_param(:remind) if params.key?(:remind)
      return invoice if changes.empty?

      invoices.reschedule_invoice(V1::RescheduleInvoiceRequest.new(**which, **changes), deadline:).invoice
    end

    # In the shared demo a visitor changes, sends and cancels only what a visitor wrote. Always true.
    def visitors_own!
      return true if SharedDemo::Invoices.own?(find)

      raise api_error(403, "permission_error", "shared_demo", SharedDemo::MESSAGE)
    end

    def kind_param
      KINDS.fetch(params.fetch(:kind, "invoice").to_s) { invalid!("kind must be invoice or quote", "kind") }
    end

    def small_integer(name)
      value = integer_param(name)
      value.between?(0, 10_000) ? value : invalid!("#{name} must be a number of days", name.to_s)
    end

    def boolean_param(name)
      { "true" => true, "false" => false }.fetch(params[name].to_s) { invalid!("#{name} must be true or false", name.to_s) }
    end

    def invalid!(message, param)
      raise api_error(400, "invalid_request_error", "parameter_invalid", message, param:)
    end
  end
end
