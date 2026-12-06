# frozen_string_literal: true

require "time"
require_relative "base"

module Jwallet
  module StripeBridge
    module Activities
      # Stripe Identity activities for the BuyerVerification workflow. Stripe
      # collects the document and selfie on its hosted page; J-Wallet sends
      # only ids and reads back only the outcome, never verified_outputs.
      class CreateVerificationSession < Base
        activity_name "StripeCreateVerificationSession"

        # input (core's VerificationRequest plus workflow_id and return_url):
        # check_id, buyer_id, idempotency_key, workflow_id, return_url.
        # Returns {"session_id"}. The key is committed in core first, so a
        # retry after a lost response returns the same session.
        def execute(input)
          session = stripe_call(idempotency_key: fetch(input, :idempotency_key)) do |client, opts|
            client.v1.identity.verification_sessions.create(self.class.params(input), opts)
          end
          { "session_id" => session.id }
        end

        def self.params(input)
          input = Base.plain(input)
          {
            type: "document",
            client_reference_id: input.fetch("buyer_id"),
            options: { document: { require_matching_selfie: true, require_live_capture: true } },
            return_url: input.fetch("return_url"),
            metadata: { jwallet_buyer_id: input.fetch("buyer_id"), jwallet_check_id: input.fetch("check_id"),
                        jwallet_workflow_id: input.fetch("workflow_id") }
          }
        end
      end

      # Reads a session: the outcome as core's ApplyVerificationSnapshot input,
      # plus the hosted URL while the buyer still has to submit. The URL is
      # short lived, so callers ask for it each time they send the buyer there.
      class RetrieveVerificationSession < Base
        activity_name "StripeRetrieveVerificationSession"

        # input: session_id. Returns {"snapshot", "observed_at", "url"}.
        # observed_at is taken before the read.
        def execute(input)
          observed_at = Time.now.utc.iso8601(6)
          session = stripe_call do |client, opts|
            client.v1.identity.verification_sessions.retrieve(fetch(input, :session_id), {}, opts)
          end
          session = Base.plain(session)
          { "snapshot" => self.class.snapshot(session), "observed_at" => observed_at, "url" => session["url"] }
        end

        def self.snapshot(session)
          error = session["last_error"]
          { "id" => session.fetch("id"), "status" => session.fetch("status"),
            "last_error" => error && { "code" => error["code"] } }
        end
      end
    end
  end
end
