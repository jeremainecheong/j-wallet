# frozen_string_literal: true

module Mutations
  # What the mutations on /i/<code> share: how core's refusals read to the
  # customer, and what a visitor to the shared demo may touch.
  module InvoiceAnswers
    V1 = Jwallet::Core::V1

    REFUSED = {
      "invoice_paid" => "This is already paid. You were not charged again.",
      "invoice_paying" => "A payment for this is already going through.",
      "invoice_cancelled" => "The shop cancelled this. You were not charged.",
      "invoice_accepted" => "This quote was already accepted.",
      "invoice_declined" => "This quote was already declined.",
      "invoice_expired" => "This quote is no longer open. Ask the shop for a new one."
    }.freeze

    private

    # Runs one call for the invoice at code, and turns a refusal into an answer.
    def on_invoice(code, invalid:)
      return failure(:RATE_LIMITED, "Too many tries. Wait a few minutes.") unless within_limit?(:invoice)
      return failure(:SHARED_DEMO, SharedDemo::MESSAGE) if SharedDemo.on? && !SharedDemo::Invoices.own?(look_up(code))

      { **yield, errors: [] }
    rescue GRPC::NotFound
      failure(:NOT_FOUND, "There is nothing at this address.")
    rescue GRPC::InvalidArgument
      failure(:INVALID, invalid)
    rescue GRPC::FailedPrecondition => e
      failure(:NOT_PAYABLE, REFUSED.fetch(e.metadata["error-code"], "The shop is not taking payments at the moment."))
    rescue GRPC::Aborted, GRPC::Unavailable, GRPC::DeadlineExceeded
      failure(:RETRY, "We could not reach the shop. Try again; you will not be charged twice.")
    end

    def look_up(code) = core.invoices.resolve_invoice(V1::ResolveInvoiceRequest.new(code:), deadline: core_deadline).invoice
    def failure(code, message) = { errors: [user_error(code.to_s, message)] }
  end
end
