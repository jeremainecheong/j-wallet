# frozen_string_literal: true

require "net/http"
require "temporalio/client"

# Onboards a merchant for demos and the end-to-end stack: core records the
# application, the MerchantOnboarding workflow (ruby/orchestrator) creates the
# Stripe connected account and hands out the onboarding link.
#
# Against the Stripe fake, following the link completes verification, so the
# merchant is ready to take payments when this returns. Against the Stripe
# sandbox a person must open the link and fill in Stripe's test form.
module MerchantOnboarding
  WORKFLOW = "MerchantOnboarding"
  TASK_QUEUE = "jwallet-core"

  module_function

  def workflow_id(merchant_id) = "merchant-onboarding-#{merchant_id}"

  # Returns {"url" => onboarding link, "eligible" => bool}.
  def run(merchant_id, legal_name:, email:, follow_link:, timeout: 60)
    submit(merchant_id, legal_name:, email:)
    client.start_workflow(WORKFLOW, { "merchant_id" => merchant_id }, id: workflow_id(merchant_id), task_queue: TASK_QUEUE,
                                                                      id_conflict_policy: Temporalio::WorkflowIDConflictPolicy::USE_EXISTING)
    link = client.workflow_handle(workflow_id(merchant_id))
                 .execute_update("onboarding_link", { "return_url" => return_url, "refresh_url" => return_url })
    return { "url" => link["url"], "eligible" => false } unless follow_link

    complete(merchant_id, link["url"])
    { "url" => link["url"], "eligible" => wait_until_eligible(merchant_id, timeout) }
  end

  def submit(merchant_id, legal_name:, email:)
    v1 = Jwallet::Core::V1
    person = v1::Person.new(first_name: "Demo", last_name: "Representative", email:)
    CoreClient.onboarding.submit_application(
      v1::SubmitApplicationRequest.new(
        idempotency: v1::IdempotencyContext.new(actor: "ops:onboarding", key: "submit-#{merchant_id}"),
        merchant_id:, business_type: "company", legal_name:, country: "US", support_email: email,
        representative: person, capabilities: ["card_payments"]
      ), deadline: CoreClient.deadline
    )
  rescue GRPC::FailedPrecondition
    nil # already applied
  end

  # Opens the link as the merchant would, then tells the workflow the
  # merchant is back so it re-reads the account (Stripe's advice for
  # return_url) rather than waiting only for the webhook.
  def complete(merchant_id, url)
    Net::HTTP.get_response(URI(url))
    client.workflow_handle(workflow_id(merchant_id)).signal("stripe_event", { "type" => "onboarding.returned" })
  end

  def wait_until_eligible(merchant_id, timeout)
    deadline = Time.now + timeout
    until Time.now > deadline
      return true if eligible?(merchant_id)

      sleep 1
    end
    false
  end

  def eligible?(merchant_id)
    onboarding = CoreClient.onboarding.get_onboarding(Jwallet::Core::V1::GetOnboardingRequest.new(merchant_id:),
                                                      deadline: CoreClient.deadline).onboarding
    onboarding.eligibility.any? { |e| e.product == "accept_payments" && e.eligible }
  end

  def return_url = ENV.fetch("ONBOARDING_RETURN_URL", "http://localhost:3000/dashboard")

  def client = PaymentWorkflows.client
end
