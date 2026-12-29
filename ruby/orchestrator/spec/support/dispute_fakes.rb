# frozen_string_literal: true

require "temporalio/activity"
require "temporalio/error"

# In-memory stand-ins for Stripe's dispute API and core's DisputesService.
module DisputeFakes
  # Stripe's side: dispute objects by id.
  class Stripe
    attr_reader :calls, :disputes
    attr_accessor :reject_updates, :outage

    def initialize
      @calls = []
      @disputes = {}
      @mutex = Mutex.new
    end

    def open(id, status: "needs_response") = @disputes[id] = { "id" => id, "object" => "dispute", "status" => status }

    def call(name, input)
      @mutex.synchronize do
        @calls << [name, input]
        raise Temporalio::Error::ApplicationError.new("stripe down", type: "StripeTransient") if outage

        public_send(name, input)
      end
    end

    def retrieve(input) = @disputes.fetch(input.fetch("stripe_dispute_id"))

    def update(input)
      if reject_updates
        raise Temporalio::Error::ApplicationError.new("past the evidence deadline", type: "StripeInvalidRequest",
                                                                                    non_retryable: true)
      end

      dispute = retrieve(input)
      dispute["status"] = "under_review" if input["submit"]
      dispute
    end

    def close(input) = retrieve(input).merge!("status" => "lost")

    def names = @calls.map(&:first)

    def activities
      { "StripeRetrieveDispute" => :retrieve, "StripeUpdateDispute" => :update, "StripeCloseDispute" => :close }
        .map { |activity, method| Temporalio::Activity::Definition::Info.new(name: activity) { |input| call(method, input) } }
    end
  end

  # Core's side, with DisputesClient's interface.
  class Core
    attr_reader :log, :cases

    def initialize
      @log = []
      @cases = {}
      @mutex = Mutex.new
    end

    def open_case(stripe_dispute_id, evidence: {}, due_in: 7 * 24 * 3600, status: "NEEDS_RESPONSE")
      id = "case-#{stripe_dispute_id}"
      @cases[id] = { "dispute_id" => id, "stripe_dispute_id" => stripe_dispute_id, "status" => status,
                     "disposition" => nil, "evidence" => evidence, "evidence_submitted_at" => nil,
                     "evidence_due_by" => (Time.now + due_in).utc.iso8601, "closed_at" => nil }
    end

    def apply_stripe_dispute(dispute:, stripe_event_id: nil)
      sync(:apply, stripe_event_id) do
        found = @cases.values.find { |c| c["stripe_dispute_id"] == dispute["id"] } || open_case(dispute["id"])
        status = dispute["status"].upcase
        found["status"] = status
        found["disposition"] ||= status if %w[WON LOST WARNING_CLOSED].include?(status)
        found
      end
    end

    def get_dispute(dispute_id: nil, stripe_dispute_id: nil)
      sync(:get) { @cases[dispute_id] || @cases.values.find { |c| c["stripe_dispute_id"] == stripe_dispute_id } }
    end

    def record_submission(dispute_id:, actor:, dispute:)
      @cases.fetch(dispute_id)["evidence_submitted_at"] ||= Time.now.utc.iso8601
      sync(:submitted, actor) { nil }
      apply_stripe_dispute(dispute:)
    end

    def record_acceptance(dispute_id:, actor:, reason:, dispute:)
      @cases.fetch(dispute_id)["disposition"] ||= "ACCEPTED"
      sync(:accepted, actor, reason) { nil }
      apply_stripe_dispute(dispute:)
    end

    def add_note(dispute_id:, kind:, actor:, detail: {})
      sync(:note, kind, actor) { @cases.fetch(dispute_id) }
      _ = detail
      @cases.fetch(dispute_id)
    end

    def notes = @log.select { |entry| entry.first == :note }.map { |entry| entry[1] }

    private

    def sync(*entry)
      @mutex.synchronize do
        @log << entry
        result = yield
        result&.dup
      end
    end
  end
end
