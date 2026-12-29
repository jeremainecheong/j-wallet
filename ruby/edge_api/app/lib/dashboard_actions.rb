# frozen_string_literal: true

# Adds what a team member did through the merchant API to the organisation's
# history. The action has already happened, so a failure here is logged and
# never changes the response.
module DashboardActions
  NAMES = {
    "orders#create" => "order.created", "orders#confirm" => "order.paid", "orders#capture" => "order.captured",
    "orders#void" => "order.voided", "refunds#create" => "refund.created", "disputes#update" => "dispute.updated",
    "disputes#close" => "dispute.accepted", "webhook_endpoints#create" => "webhook.created",
    "webhook_endpoints#disable" => "webhook.disabled", "webhook_endpoints#resend" => "webhook.resent",
    "payment_links#create" => "payment_link.created", "payment_links#update" => "payment_link.changed",
    "invoices#create" => "invoice.created", "invoices#update" => "invoice.changed", "invoices#discard" => "invoice.discarded",
    "invoices#deliver" => "invoice.sent", "invoices#cancel" => "invoice.cancelled", "invoices#remind" => "invoice.reminded",
    "invoices#record_payment" => "invoice.payment_recorded", "invoices#remove_payment" => "invoice.payment_removed",
    "overviews#update" => "invoice.settings_changed",
    "items#create" => "till_item.created", "items#update" => "till_item.changed", "items#archive" => "till_item.removed",
    "stock#update" => "till_item.counted",
    "stores#update" => "store.changed", "orders#cancel" => "store_order.cancelled",
    "registers#update" => "till.changed",
    "payouts#create" => "payout.requested", "payouts#schedule" => "payout.schedule_changed",
    "accounts#onboarding_link" => "business.verification_opened"
  }.freeze

  module_function

  def record(session, controller:, action:, target:)
    v1 = Jwallet::Core::V1
    CoreClient.accounts.record_audit_event(
      v1::RecordAuditEventRequest.new(
        actor: v1::OrganisationActor.new(user_id: session.user_id, organisation_id: session.organisation_id),
        action: NAMES.fetch("#{controller}##{action}") { "#{controller.singularize}.#{action}" },
        target: target.to_s, detail_json: { mode: session.mode.downcase }.to_json
      ), deadline: CoreClient.deadline
    )
  rescue GRPC::BadStatus => e
    Rails.logger.error("dashboard action not recorded: #{controller}##{action} user=#{session.user_id} #{e.class}")
  end
end
