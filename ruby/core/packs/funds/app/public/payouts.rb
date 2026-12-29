# frozen_string_literal: true

# Merchant payouts: J-Wallet decides when a merchant is paid and records each
# step only on evidence from Stripe.
#
# Life of a payout (funds.payouts.status):
#
#   PENDING      created: money moved from available to payout_in_transit in
#                one journal, claiming postings on the available account that
#                no earlier payout claimed.
#   TRANSFERRED  Stripe returned the Transfer to the connected account.
#   PAID         Stripe reported the Payout paid (payout.paid or a read).
#   FAILED       Stripe rejected or failed the Payout, before or after paid.
#   RELEASED     the money is back in the merchant's available balance:
#                directly if the Transfer was rejected, otherwise after a
#                Stripe Transfer Reversal.
#
# Most payouts run by schedule (create) and take everything that may leave. A
# shop can also ask for one (request): part or all of the balance, instantly
# for a fee or the standard way for free. An instant payout that cannot go
# instantly carries on as a standard one and gives the fee back (downgrade).
#
# Nothing here calls Stripe or waits: the payout workflow in the orchestrator
# does that and reports each outcome through these functions, which are safe
# to call again with the same evidence.
module Payouts
  PAYOUTS = Sequel[:funds][:payouts]
  ITEMS = Sequel[:funds][:payout_items]
  SCHEDULES = Sequel[:funds][:payout_schedules]
  EVENTS_TOPIC = "jwallet.payments.v1"
  METHODS = %w[STANDARD INSTANT].freeze
  FREQUENCIES = %w[DAILY WEEKLY MONTHLY MANUAL].freeze
  # The least a shop can ask for. Leaves Stripe's 0.50 minimum after the fee.
  MINIMUM = 100
  # When the orchestrator's daily-payouts schedule runs (PAYOUTS_CRON).
  RUN_HOUR_UTC = 2

  class Error < StandardError; end
  class NotFound < Error; end
  class InvalidRequest < Error; end
  # The evidence does not fit the payout's state, e.g. a second transfer id.
  class Conflict < Error; end

  # The shop may not have this payout now. code says why, for the dashboard.
  class Refused < Error
    attr_reader :code

    def initialize(code, message)
      @code = code
      super(message)
    end
  end

  module_function

  # Pays out the merchant's whole available balance in a currency, once per
  # idempotency key (the workflow uses its own id). Returns the payout as a
  # Hash with string keys, or {"payout_id" => nil, "reason" => ...} when there
  # is too little to pay or the merchant cannot receive payouts.
  def create(db, actor:, key:, merchant_id:, currency:, minimum: 1)
    Creator.new(db).call(actor:, key:, merchant_id:, currency:, minimum:)
  end

  # Pays out what the shop asks for, once per idempotency key. gross is what
  # leaves its balance and fee the fee it was shown, both in minor units.
  # Returns the payout; raises Refused when it may not go. The caller starts
  # PayoutWorkflow with the payout's own workflow_id.
  def request(db, actor:, key:, merchant_id:, currency:, gross:, method:, fee: 0, requested_by: nil)
    Request.new(db).call(actor:, key:, merchant_id:, currency:, gross:, method:, fee:, requested_by:)
  end

  # What the shop could pay itself now, what it would cost and what is in the way.
  def options(db, merchant_id:, currency:)
    Merchants.find!(db, merchant_id)
    Jwallet::Shared::Db.transaction(db) { Options.new(db, merchant_id:, currency:).to_h }
  end

  # When the regular payouts run. Returns the schedule as a Hash.
  def set_schedule(db, merchant_id:, frequency:, weekday: nil, day_of_month: nil, updated_by: nil)
    Schedule.set(db, merchant_id:, frequency:, weekday:, day_of_month:, updated_by:).to_h
  end

  # What the merchant owes the platform: how far its pending balance is below
  # zero, after a dispute fee or a refund of money already released.
  def owed(db, merchant_id, currency) = [-Funds.merchant_pending_balance(db, merchant_id, currency), 0].max

  # Stripe returned the Transfer for this payout. PENDING -> TRANSFERRED.
  def record_transfer(db, payout_id:, stripe_transfer_id:)
    Transitions.new(db).record_transfer(payout_id, stripe_transfer_id)
  end

  # Stripe returned the Payout object; no money moves until it is paid.
  # estimated_arrival is when Stripe expects it at the bank.
  def record_payout_sent(db, payout_id:, stripe_payout_id:, estimated_arrival: nil)
    Transitions.new(db).record_payout_sent(payout_id, stripe_payout_id, estimated_arrival)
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

  # An instant payout could not go instantly, before it was paid: it carries on
  # as a standard payout and its fee goes back to the balance.
  def downgrade(db, payout_id:, failure_code:, stripe_payout_id: nil)
    Transitions.new(db).downgrade(payout_id, failure_code, stripe_payout_id)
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

  # Merchants with at least `minimum` available in a currency whose payout
  # schedule names this date, in the order of their ids: a page of `limit` from `after`, or all. Eligibility
  # for payouts is checked again at create.
  def due(db, currency:, minimum: 1, date: Time.now.utc.to_date, after: nil, limit: nil)
    owner = Sequel[:ledger_accounts][:owner_id]
    funded = db[Ledger::ACCOUNTS].join(Ledger::BALANCES, ledger_account_id: :id)
                                 .where(owner_type: "merchant", purpose: "available", currency:)
                                 .where { amount >= minimum }
    funded = funded.where { |o| o.>(owner, after) } if after
    Schedule.due_on(funded, owner, date).order(:owner_id).limit(limit).select_map(:owner_id)
  end

  # Where the merchant's money goes on Stripe, from the onboarding pack:
  # nil, or {stripe_account_id:, eligible:, reasons: [...], bank: {...} or nil}. Until Connect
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
      "method" => row[:method], "requested_method" => row[:requested_method], "origin" => row[:origin],
      "fee_minor" => row[:fee], "waived_fee_minor" => row[:waived_fee], "remainder_minor" => row[:remainder],
      "instant_failure_code" => row[:instant_failure_code], "bank_account_id" => row[:bank_account_id],
      "bank_name" => row[:bank_name], "bank_last4" => row[:bank_last4],
      "workflow_id" => row[:workflow_id] || "payout-#{row[:id]}",
      **%i[created_at transferred_at estimated_arrival failed_at released_at].to_h { [it.to_s, row[it]&.utc&.iso8601] },
      "paid_at" => paid_at(row)
    }
  end
end
