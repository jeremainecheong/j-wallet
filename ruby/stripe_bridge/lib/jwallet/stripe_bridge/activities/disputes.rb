# frozen_string_literal: true

require_relative "base"

module Jwallet
  module StripeBridge
    module Activities
      # Dispute activities for DisputeWorkflow. Each returns Stripe's dispute
      # object as a plain Hash, which the workflow hands to core's
      # DisputesService to record.
      class RetrieveDispute < Base
        activity_name "StripeRetrieveDispute"

        def execute(input)
          id = fetch(input, :stripe_dispute_id)
          stripe_call { |client, opts| Base.plain(client.v1.disputes.retrieve(id, {}, opts)) }
        end
      end

      # Sends the draft evidence and, with submit, submits it for review (no
      # further changes are possible after that). The key includes a revision
      # so a retry repeats the same update but a later revision is new.
      class UpdateDispute < Base
        activity_name "StripeUpdateDispute"

        # input: dispute_id, stripe_dispute_id, evidence (Hash), submit (bool),
        # revision (optional, defaults to "submit" or "draft")
        def execute(input)
          id = fetch(input, :stripe_dispute_id)
          submit = optional(input, :submit) ? true : false
          revision = optional(input, :revision) || (submit ? "submit" : "draft")
          params = { evidence: optional(input, :evidence) || {}, submit: }
          stripe_call(idempotency_key: "#{fetch(input, :dispute_id)}:evidence:#{revision}") do |client, opts|
            Base.plain(client.v1.disputes.update(id, params, opts))
          end
        end
      end

      # Accepts the dispute: Stripe closes it as lost. Cannot be undone.
      class CloseDispute < Base
        activity_name "StripeCloseDispute"

        def execute(input)
          id = fetch(input, :stripe_dispute_id)
          stripe_call(idempotency_key: "#{fetch(input, :dispute_id)}:close") do |client, opts|
            Base.plain(client.v1.disputes.close(id, {}, opts))
          end
        end
      end
    end
  end
end
