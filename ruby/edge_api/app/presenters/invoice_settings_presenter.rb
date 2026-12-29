# frozen_string_literal: true

# What a shop's new invoices start with.
module InvoiceSettingsPresenter
  module_function

  # today is the date where the shop is.
  def call(settings)
    { address: settings.address, note: settings.note, due_days: settings.due_days, remind: settings.remind,
      today: settings.today }
  end
end
