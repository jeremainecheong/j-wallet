# frozen_string_literal: true

module Risk
  # The answer to one request, for the use case to obey (see Risk).
  class Check
    attr_reader :attempt, :verdict

    def initialize(attempt, verdict, signals: {}, degraded: false)
      @attempt = attempt
      @verdict = verdict
      @signals = signals
      @degraded = degraded
      @enforced = Risk.mode == "enforce"
    end

    # Call inside the money's transaction, first thing. Raises Refused, or
    # returns and lets the use case go on. known: what the use case has read
    # by now (amount, currency, merchant_id, buyer_id), for when the check
    # could not read it itself.
    def enforce!(db, **known)
      @ran = true
      @attempt = @attempt.with(order_id: known[:order_id]) if known[:order_id]
      reconsider(known) if @degraded
      return if !@enforced || @verdict.action == "ALLOW" || held?
      return if @verdict.action == "HOLD" && Reviews.use_pass(db, @attempt)

      save_now
      raise Refused, refusal
    end

    # For a caller that carries out many requests together: may this one go
    # ahead with nothing more to do? If not, it goes through enforce! and
    # review! by itself. known: as for enforce!.
    def clear?(**known)
      @attempt = @attempt.with(order_id: known[:order_id]) if known[:order_id]
      reconsider(known) if @degraded
      @ran = !@enforced || @verdict.action == "ALLOW"
    end

    def degraded? = @degraded

    # A payment to take, while the shop's money is kept back.
    def held? = @enforced && @verdict.action == "HOLD" && @attempt.payment?

    # Opens the review of a held payment, in the money's transaction. It waits
    # until the money is there (Reviews.open!).
    def review!(db) = held? ? Reviews.start(db, assessment_id: @attempt.id, **review) : nil

    # Keeps the check once the request went through. reference_id: what it
    # became. A replayed request did nothing new and is not counted again.
    def record(reference_id = nil)
      Writer.assessment(row.merge(reference_id:)) if @ran
    end

    private

    def reconsider(known)
      @attempt = @attempt.with(**known)
      @verdict = Fallback.call(@attempt)
    end

    # The refusal must be there for staff even if core stops now, and a
    # paused request needs its review: nobody is told "we are checking" when
    # nobody would. Both go through the checks' own connection, because the
    # caller's transaction is about to be undone.
    def save_now
      Writer.save(row)
      Reviews.pause(assessment_id: @attempt.id, **review) if refusal == "under_review"
    rescue Sequel::Error
      raise Refused, "check_unavailable" if refusal == "under_review"

      Writer.assessment(row)
    end

    def refusal
      return "check_unavailable" if @degraded
      return "under_review" if @verdict.action == "HOLD"
      return "stopped_for_safety" unless @attempt.payment?

      @verdict.sign_in ? "sign_in_to_pay" : "payment_blocked"
    end

    def review
      { **@attempt.to_h.slice(:operation, :amount, :currency, :buyer_id, :merchant_id, :counterparty_id, :order_id),
        subject: @attempt.subject, score: @verdict.score, reasons: @verdict.reasons }
    end

    def row
      answer = @verdict.to_h.slice(:action, :score, :reasons)
      { **@attempt.kept, **answer, enforced: @enforced, degraded: @degraded, signals: @signals }
    end
  end
end
