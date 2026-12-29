# frozen_string_literal: true

module RiskDesk
  # One decision with everything that follows from it, in one transaction.
  # Locks go payment, then review, then hold, as when a payment is refunded.
  class Decide
    REFUND_REASON = "Refunded by us: this payment did not come from the card's or account's owner"
    ASSESSMENTS = Sequel[:risk][:assessments]
    # What may go on a list, and where the check kept it.
    REMEMBER = { "buyer" => :buyer_id, "merchant" => :merchant_id, "card" => :card_key, "device" => :device_key }.freeze
    TRUSTABLE = %w[buyer merchant].freeze
    PAYOUT_KINDS = %w[merchant].freeze
    PERSON_KINDS = %w[buyer card device].freeze

    def initialize(db, operator:, ip:)
      @db = db
      @operator = operator
      @ip = ip
    end

    def call(review_id:, approve:, note:, remember:)
      status = approve ? "APPROVED" : "DECLINED"
      Jwallet::Shared::Db.transaction(@db) do
        review = find!(review_id)
        check_kinds!(review, approve, remember)
        next earlier(review) if decided_the_same?(review, status)

        payment = Risk::PAYMENTS.include?(review[:operation])
        Payments.lock_order_for_refund!(@db, review[:order_id]) if payment
        review = Risk::Reviews.decide!(@db, review_id, status:, by: @operator.fetch("name"), note:)
        refunds = payment ? settle_payment(review, approve) : tell(review, approve)
        remember.each { put_on_list(review, it, approve, note) }
        record(review, status, remember)
        Decision.new(status:, refunds:)
      end
    rescue Risk::Reviews::AlreadyDecided
      raise Refused.new("already_decided", "Somebody has settled this already.")
    end

    private

    def find!(id)
      review = Jwallet::Shared::Ids.uuid?(id) && @db[Risk::Reviews::TABLE].where(id:).first
      review or raise Refused.new("no_such_review", "There is no such review.")
    end

    # The answer got lost on its way, so they pressed again.
    def decided_the_same?(review, status) = review[:status] == status && review[:decided_by] == @operator.fetch("name")

    def earlier(review)
      refunds = review[:status] == "DECLINED" && review[:order_id] ? Refunds.for_order(@db, review[:order_id]) : []
      Decision.new(status: review[:status], refunds:)
    end

    def check_kinds!(review, approve, kinds)
      known = review[:operation] == "payout" ? PAYOUT_KINDS : PERSON_KINDS
      known &= TRUSTABLE if approve
      wrong = kinds - known
      raise InvalidRequest, "cannot remember #{wrong.join(', ')} from this" if wrong.any?
    end

    def settle_payment(review, approve)
      Payments::KeptBack.give_back(@db, review)
      return [] if approve

      Refunds.rest_of_order(@db, order_id: review[:order_id], reason: REFUND_REASON,
                                 dispute_check: ->(ids) { Disputes.refund_blocker(@db, ids) })
    end

    # Whoever was asked to wait hears that they can go on, or that they cannot.
    def tell(review, approve)
      template = approve ? "check_passed" : "check_failed"
      data = { what: review[:operation], amount_minor: review[:amount], currency: review[:currency] }
      recipients(review).each do |email, owner|
        Jwallet::Mailer.enqueue(@db, template:, to: email, dedupe_key: "#{template}/#{review[:id]}/#{owner}", owner:, data:)
      end
      []
    end

    def recipients(review)
      if review[:operation] == "payout"
        emails = Jwallet::Mailer::Contacts.merchant_emails(@db, review[:merchant_id])
        return emails.map { [it, "merchant:#{review[:merchant_id]}"] }
      end

      email = Jwallet::Mailer::Contacts.buyer_email(@db, review[:buyer_id])
      email ? [[email, "buyer:#{review[:buyer_id]}"]] : []
    end

    def put_on_list(review, kind, approve, note)
      column = REMEMBER.fetch(kind)
      value = review[column] || @db[ASSESSMENTS].where(id: review[:assessment_id]).get(column) or return
      Risk::Entries.add(@db, kind:, value:, treatment: approve ? "TRUST" : "BLOCK", by: @operator.fetch("name"),
                             note: note.empty? ? "From a review" : note)
    end

    def record(review, status, remember)
      Audit.record(@db, action: "risk.review_#{status.downcase}", actor_type: "operator",
                        actor_id: @operator.fetch("operator_id"), target: "risk_review:#{review[:id]}", ip: @ip,
                        details: { actor_name: @operator.fetch("name"), operation: review[:operation],
                                   amount_minor: review[:amount], remember: })
    end
  end
end
