# frozen_string_literal: true

module Invoicing
  # GET  /invoicing/summary   what the shop is owed, and what came in lately
  # GET  /invoicing/settings  what new invoices start with
  # POST /invoicing/settings  {address, note, due_days, remind}
  class OverviewsController < ::V1::BaseController
    include SessionOnly

    self.write_permission = "payments.manage"

    def summary
      sums = invoices.get_invoice_summary(V1::GetInvoiceSummaryRequest.new(merchant_id:), deadline:)
      render json: %w[unpaid overdue collected].to_h { |name|
        [name, { count: sums["#{name}_count"], amount: sums[name].amount_minor, currency: sums[name].currency.downcase }]
      }
    end

    def settings
      render json: InvoiceSettingsPresenter.call(invoices.get_invoice_settings(V1::GetInvoiceSettingsRequest.new(merchant_id:),
                                                                               deadline:))
    end

    def update
      due_days = integer_param(:due_days)
      due_days = -1 unless due_days.between?(0, 10_000) # core says what is allowed
      settings = V1::InvoiceSettings.new(address: params[:address].to_s, note: params[:note].to_s, due_days:,
                                         remind: params[:remind].to_s == "true")
      saved = invoices.set_invoice_settings(V1::SetInvoiceSettingsRequest.new(merchant_id:, settings:), deadline:)
      render json: InvoiceSettingsPresenter.call(saved)
    end

    private

    def invoices = CoreClient.invoices
    def deadline = CoreClient.deadline
  end
end
