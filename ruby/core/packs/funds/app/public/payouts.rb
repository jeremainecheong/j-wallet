# frozen_string_literal: true

# Merchant payouts: J-Wallet decides when a merchant is paid and records each
# step only on evidence from Stripe.
#
# Life of a payout (funds.payouts.status):
#
#   PENDING      created: the merchant's whole available balance moved to
#                payout_in_transit in one journal, claiming every posting on
#                the available account that no earlier payout claimed.
#   TRANSFERRED  Stripe returned the Transfer to the connected account.
#   PAID         Stripe reported the Payout paid (payout.paid or a read).
#   FAILED       Stripe rejected or failed the Payout, before or after paid.
#   RELEASED     the money is back in the merchant's available balance:
#                directly if the Transfer was rejected, otherwise after a
#                Stripe Transfer Reversal.
#
# Nothing here calls Stripe or waits: the payout workflow in the orchestrator
# does that and reports each outcome through these functions, which are safe
# to call again with the same evidence.
module Payouts
  PAYOUTS = Sequel[:funds][:payouts]
  ITEMS = Sequel[:funds][:payout_items]
  EVENTS_TOPIC = "jwallet.payments.v1"

  class Error < StandardError; end
  class NotFound < Error; end
  class InvalidRequest < Error; end
  # The evidence does not fit the payout's state, e.g. a second transfer id.
  class Conflict < Error; end

  module_function

  # Pays out the merchant's whole available balance in a currency, once per
  # idempotency key (the workflow uses its own id). Returns the payout as a
  # Hash with string keys, or {"payout_id" => nil, "reason" => ...} when there
  # is too little to pay or the merchant cannot receive payouts.
  def create(db, actor:, key:, merchant_id:, currency:, minimum: 1)
    Creator.new(db).call(actor:, key:, merchant_id:, currency:, minimum:)
  end

  # Stripe returned the Transfer for this payout. PENDING -> TRANSFERRED.
  def record_transfer(db, payout_id:, stripe_transfer_id:)
    Transitions.new(db).record_transfer(payout_id, stripe_transfer_id)
  end

  # Stripe returned the Payout object; no money moves until it is paid.
  def record_payout_sent(db, payout_id:, stripe_payout_id:)
    Transitions.new(db).record_payout_sent(payout_id, stripe_payout_id)
  end

  # Stripe says the Payout is paid. TRANSFERRED -> PAID.
  def mark_paid(db, payout_id:, stripe_payout_id:)
    Transitions.new(db).mark_paid(payout_id, stripe_payout_id)
  end

  # Stripe rejected or failed the Payout. PENDING, TRANSFERRED or PAID ->
  # FAILED. A failure after PAID returns the money to the connected account
  # in the ledger.
  def mark_failed(db, payout_id:, failure_code:)
    Transitions.new(db).mark_failed(payout_id, failure_code)
  end

  # Returns the money to the merchant's available balance. Allowed from
  # PENDING with no transfer (Stripe rejected the Transfer) and from FAILED
  # once Stripe returned the Transfer Reversal (stripe_reversal_id).
  def release(db, payout_id:, stripe_reversal_id: nil)
    Transitions.new(db).release(payout_id, stripe_reversal_id)
  end

  def find!(db, payout_id)
    raise NotFound, "payout #{payout_id} not found" unless Jwallet::Shared::Ids.uuid?(payout_id)

    db[PAYOUTS].where(id: payout_id).first or raise NotFound, "payout #{payout_id} not found"
  end

  # One merchant's payouts, newest first. starting_after is the last payout
  # id of the previous page. Returns [payouts as Hashes, has_more].
  def list(db, merchant_id:, limit: 10, starting_after: nil)
    limit = 10 if limit.to_i.zero?
    raise InvalidRequest, "limit must be between 1 and 100" unless limit.between?(1, 100)
    raise InvalidRequest, "merchant_id must be a UUID" unless Jwallet::Shared::Ids.uuid?(merchant_id)

    scope = db[PAYOUTS].where(merchant_id:)
    if starting_after && !starting_after.empty?
      cursor = find!(db, starting_after)
      raise InvalidRequest, "starting_after must be one of this merchant's payouts" unless cursor[:merchant_id] == merchant_id

      scope = scope.where(Sequel.lit("(created_at, id) < (?, ?)", cursor[:created_at], cursor[:id]))
    end
    rows = scope.reverse(:created_at, :id).limit(limit + 1).all
    [rows.first(limit).map { to_h(it) }, rows.length > limit]
  end

  # The components behind a payout and whether they reconcile with it.
  def explain(db, payout_id)
    Explanation.new(db).call(find!(db, payout_id))
  end

  # The payout in a few signed figures (sales, fees, refunds, disputes, held,
  # other) that add up to it. See Statement.
  def summary(db, payout_id) = Statement.new(db).summary(find!(db, payout_id))

  # The sales, refunds, disputes and reserves a payout is made of, oldest
  # first. starting_after is the last line id of the previous page. Returns
  # [payout as a Hash, lines as Hashes, has_more].
  def transactions(db, payout_id, limit: Statement::DEFAULT_LIMIT, starting_after: nil)
    payout = find!(db, payout_id)
    [to_h(payout), *Statement.new(db).page(payout, limit:, starting_after:)]
  end

  # Merchants with at least `minimum` available in a currency, for the
  # scheduler. Eligibility for payouts is checked again at create.
  def due(db, currency:, minimum: 1)
    db[Ledger::ACCOUNTS].join(Ledger::BALANCES, ledger_account_id: :id)
                        .where(owner_type: "merchant", purpose: "available", currency:)
                        .where { amount >= minimum }
                        .order(:owner_id).select_map(:owner_id)
  end

  # Where the merchant's money goes on Stripe, from the onboarding pack:
  # nil, or {stripe_account_id:, eligible:, reasons: [...]}. Until Connect
  # onboarding provides Merchants.payout_destination, no merchant has a
  # destination and every payout is skipped. Replaceable in tests.
  def destination_lookup
    @destination_lookup ||= lambda do |db, merchant_id|
      Merchants.payout_destination(db, merchant_id) if Merchants.respond_to?(:payout_destination)
    end
  end

  def destination_lookup=(lookup)
    @destination_lookup = lookup
  end

  # Nil once the bank sent a paid payout back.
  def paid_at(row) = row[:status] == "PAID" ? row[:paid_at]&.utc&.iso8601 : nil

  def to_h(row)
    {
      "payout_id" => row[:id], "merchant_id" => row[:merchant_id], "stripe_account_id" => row[:stripe_account_id],
      "amount_minor" => row[:amount], "currency" => row[:currency], "status" => row[:status],
      "component_count" => row[:component_count], "journal_id" => row[:journal_id],
      "stripe_transfer_id" => row[:stripe_transfer_id], "stripe_payout_id" => row[:stripe_payout_id],
      "stripe_reversal_id" => row[:stripe_reversal_id], "failure_code" => row[:failure_code],
      "created_at" => row[:created_at]&.utc&.iso8601, "paid_at" => paid_at(row)
    }
  end
end
