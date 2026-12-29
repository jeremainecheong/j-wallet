# frozen_string_literal: true

require "json"
require "securerandom"

module Risk
  # What waits for a person to look at. Moving money when one is decided is
  # the caller's part (RiskDesk); here is only the review's own state.
  #
  #   WAITING -> OPEN     a held payment: its money has arrived and is kept back
  #   OPEN -> APPROVED    fine. Something that was paused may go through now.
  #        -> DECLINED    fraud. The same thing is refused for 30 days.
  #        -> CLOSED      settled by other events: a refund, a dispute
  module Reviews
    TABLE = Sequel[:risk][:reviews]
    UNDECIDED = %w[WAITING OPEN].freeze
    # How long an approval lets a paused request through.
    PASS = "72 hours"

    class NotFound < StandardError; end
    # Somebody else decided first.
    class AlreadyDecided < StandardError; end

    module_function

    # A held payment on its way. Paying the same order again joins its review.
    def start(db, assessment_id:, **review) = put(db, status: "WAITING", assessment_id:, **review)

    # Something that was stopped until somebody has looked. Trying again while
    # it waits counts up; it does not open another.
    def pause(assessment_id:, **review) = put(Db.connection, status: "OPEN", assessment_id:, **review)

    # The review of an order's payment, locked, or nil.
    def for_order(db, order_id, status: UNDECIDED)
      db[TABLE].where(subject: "payment:#{order_id}", status:).for_update.first
    end

    # The held payment went through: now there is something to decide.
    def open!(db, id, hold_id:, reference_id:, amount:)
      db[TABLE].where(id:, status: "WAITING").update(status: "OPEN", hold_id:, reference_id:, amount:,
                                                     created_at: Sequel.function(:now))
    end

    def close!(db, id, note)
      db[TABLE].where(id:, status: UNDECIDED).update(status: "CLOSED", note:, decided_at: Sequel.function(:now))
    end

    # Records a decision, once. Returns the review as it was.
    def decide!(db, id, status:, by:, note:)
      Jwallet::Shared::Db.require_transaction!(db)
      review = Jwallet::Shared::Ids.uuid?(id) && db[TABLE].where(id:).for_update.first
      raise NotFound, "review #{id} not found" unless review
      raise AlreadyDecided, "this was already #{review[:status].downcase}" unless review[:status] == "OPEN"

      changes = { status:, decided_by: by, note:, decided_at: Sequel.function(:now) }
      if status == "APPROVED" && !PAYMENTS.include?(review[:operation])
        changes[:pass_until] =
          Sequel.lit("now() + ?::INTERVAL", PASS)
      end
      db[TABLE].where(id:).update(changes)
      review
    end

    # Uses up an approval, in the money's transaction. For up to the approved
    # amount; a payout's lasts for its whole time, as the balance grows while
    # the shop waits.
    def use_pass(db, attempt)
      passes = db[TABLE].where(subject: attempt.subject, status: "APPROVED").where { pass_until > Sequel.function(:now) }
      passes = passes.where(pass_used_at: nil).where { amount >= attempt.amount } unless attempt.operation == "payout"
      passes.returning(:id).update(pass_used_at: Sequel.function(:now)).any?
    end

    def put(db, reasons:, **review)
      latest = %i[assessment_id amount score reasons].to_h { [it, Sequel[:excluded][it]] }
      # The same request again (a transaction that ran twice) changes nothing.
      another = Sequel.~(Sequel[:reviews][:assessment_id] => Sequel[:excluded][:assessment_id])
      row = { id: SecureRandom.uuid, reasons: Sequel.cast(JSON.generate(reasons), :jsonb), **review }
      db[TABLE].insert_conflict(target: :subject, conflict_where: { status: UNDECIDED }, update_where: another,
                                update: { **latest, tries: Sequel[:reviews][:tries] + 1 }).insert(**row)
      true
    end
    private_class_method :put
  end
end
