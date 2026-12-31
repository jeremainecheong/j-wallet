# frozen_string_literal: true

# Payment execution: orders paid from a buyer's wallet balance (here) or by
# card through Stripe (Payments::CardPayments), and card money settling in
# the platform's Stripe balance (Payments::StripeSettlements).
module Payments
  TABLE = Sequel[:payments][:payments]
  EVENTS_TOPIC = "jwallet.payments.v1"
  # Money goes back first, and to where it cost the buyer most.
  REFUND_ORDER = %w[CARD WALLET PREPAID REWARD].freeze
  # For the captured payments of one order: where(order_id:, status: "SUCCEEDED").
  # While the database believes the table is empty, which lasts minutes after many
  # rows came at once, it would otherwise read all of it and wait for everybody
  # else's payments (ADR 0025).
  CAPTURED = Sequel.lit("payments.payments@{FORCE_INDEX=payments_one_per_order_method,NO_FULL_SCAN}").freeze

  class InvalidRequest < StandardError; end

  # Final for the key: a buyer told no must not find the order paid later.
  PREPAID_REFUSALS = { Orders::NotPayable => %i[message] }.freeze
  class NotFound < StandardError; end

  module_function

  # Orders tells us about the prepaid part of orders. Called once at boot.
  def register!
    Orders.register_prepaid(PrepaidPart)
  end

  # Pays a CREATED order in full from a wallet, once per idempotency key.
  # reward is how much of the buyer's credit at this shop to use (minor units).
  # expected is the price the buyer agreed to, the reward still in it.
  # Returns {"payment_id", "journal_id", "order_id", "fee_minor"}, and "reward"
  # at a shop with rewards (Rewards::Visit#record!).
  # The block, if any, gets the paid order's row where that is at hand.
  #
  # Payments that arrive at about the same time share one transaction
  # (PaymentGroup); what is out of the ordinary has one to itself (WalletPayment).
  def pay_with_wallet(db, actor:, key:, order_id:, wallet_id:, reward: 0, expected: nil)
    if reward.zero? && Jwallet::Shared::GroupCommit.on? && Features.any?("shared_payments")
      answer = Features.trying("shared_payments") { PaymentGroup.pay(db, actor:, key:, order_id:, wallet_id:, expected:) }
      yield answer.order if block_given? && answer.is_a?(PaymentGroup::Paid)
      return answer.is_a?(PaymentGroup::Paid) ? answer.result : answer unless answer == PaymentGroup::ALONE
    end
    WalletPayment.new(db).call(actor:, key:, order_id:, wallet_id:, reward:, expected:)
  end

  # The same in the caller's transaction and under its key, for packs that
  # take payments of their own (Subscriptions, Placement).
  # risk is what Risk.check said before the transaction, when the buyer is here.
  def pay_with_wallet_within(db, order_id:, wallet_id:, risk: Risk::Unchecked, reward: 0, expected: nil)
    Jwallet::Shared::Db.require_transaction!(db)
    WalletPayment.new(db).within(order_id:, wallet_id:, risk:, reward:, expected:)
  end

  # How pay_with_wallet knows a request again, and which refusals are final:
  # for Placement, which settles the same keys when the shop is elsewhere.
  def wallet_request(actor:, key:, order_id:, wallet_id:, reward: 0)
    params = { order_id:, wallet_id: }
    params[:reward] = reward unless reward.zero?
    { actor:, operation: WalletPayment::OPERATION, key:, params: }
  end

  def wallet_refusals = WalletPayment::REFUSALS

  # Pays a CREATED order whose prepaid money covers all of it, once per
  # idempotency key. expected is the order's price the buyer saw. Without an
  # account buyer_id is nil and the receipt goes to receipt_email, if they gave
  # one. Returns {"payment_id", "order_id"}.
  def pay_with_prepaid(db, actor:, key:, order_id:, expected: nil, buyer_id: nil, receipt_email: nil)
    if receipt_email && !Jwallet::Mailer::Queue.address?(receipt_email)
      raise InvalidRequest, "receipt_email is not an email address"
    end

    Idempotency.settle(db, actor:, operation: "payments.prepaid", key:, params: { order_id: }, refusals: PREPAID_REFUSALS) do
      order = Orders.lock_for_payment!(db, order_id) { buyer_id }
      raise Orders::PriceChanged, "order #{order_id} now costs #{order[:amount]}" if expected && expected != order[:amount]
      raise Orders::NotPayable, "prepaid money does not cover order #{order_id}" unless Orders.due(order).zero?

      merchant = Merchants.lock_payable!(db, order[:merchant_id])
      visit = Rewards.visit!(db, order:, merchant:, buyer_id:)
      payment_id = Jwallet::Shared::Ids.fresh
      Orders.complete!(db, order_id, payment_id:)
      visit&.record!(payment_id:, paid: 0, fee_saved: 0)
      db[TABLE].where(id: payment_id).update(buyer_id:, receipt_email:) if buyer_id || receipt_email
      { "payment_id" => payment_id, "order_id" => order_id }
    end
  end

  # The payment with its order's merchant_id, for reading.
  def find!(db, payment_id)
    with_merchant(db, db[TABLE].where(id: payment_id), payment_id)
  end

  # For use inside the transaction that refunds the payment. Takes an
  # exclusive lock on the payment row, so refunds of one payment queue and
  # each sees what the others refunded. Only a captured (SUCCEEDED) payment
  # can be refunded; an uncaptured authorization has no payment and is voided
  # instead. Returns the row with its order's merchant_id.
  def lock_for_refund!(db, payment_id)
    Jwallet::Shared::Db.require_transaction!(db)
    payment = with_merchant(db, db[TABLE].where(id: payment_id).for_update, payment_id)
    Merchants.lock_here!(db, payment[:merchant_id])
    unless payment[:status] == "SUCCEEDED"
      raise Refunds::NotRefundable, "payment #{payment_id} is #{payment[:status]}, not captured"
    end

    payment
  end

  def with_merchant(db, dataset, payment_id)
    raise NotFound, "payment #{payment_id} not found" unless Jwallet::Shared::Ids.uuid?(payment_id)

    payment = dataset.first or raise NotFound, "payment #{payment_id} not found"
    payment.merge(Orders.find!(db, payment[:order_id]).slice(:merchant_id, :prepaid_kind))
  end
  private_class_method :with_merchant

  # Locks every captured payment of an order for refunding, card legs first
  # then prepaid money and rewards (a split order has more than one), in id order within a
  # method so concurrent refunds take the locks in the same order. Returns the
  # rows with merchant_id; empty if the order has no captured payment.
  def lock_order_for_refund!(db, order_id)
    Jwallet::Shared::Db.require_transaction!(db)
    raise NotFound, "order #{order_id} not found" unless Jwallet::Shared::Ids.uuid?(order_id)

    ids = db.from(CAPTURED).where(order_id:, status: "SUCCEEDED").order(:id).select_map(%i[id method])
    if ids.empty?
      # Perhaps it was made or paid on another cluster, and this copy lags
      # behind. "Not paid" would be final, so it is only said where it is known.
      merchant_id = Orders.merchant_id_of(db, order_id) or raise NotFound, "order #{order_id} not found"
      Merchants.lock_here!(db, merchant_id)
    end
    ids.sort_by { |id, method| [REFUND_ORDER.index(method), id] }.map { |id, _| lock_for_refund!(db, id) }
  end

  # An order's captured payments (more than one for a split order). Read only.
  def succeeded_for_order(db, order_id)
    db.from(CAPTURED).where(order_id:, status: "SUCCEEDED").order(:method, :id).all
  end

  # Order id => {payment_id:, refunded_minor:} for the given orders that have
  # a captured (SUCCEEDED) payment. PENDING card refunds count as refunded
  # until they fail, as in Refunds.remaining. One statement, so a page of
  # orders costs one round trip. Read only.
  def taken_and_refunded(db, order_ids)
    ids = order_ids.select { Jwallet::Shared::Ids.uuid?(it) }
    return {} if ids.empty?

    refunds = db[Refunds::TABLE].where(order_id: ids, status: %w[PENDING SUCCEEDED])
                                .select(:order_id, Sequel.cast(nil, :uuid).as(:payment_id), :amount)
    db[TABLE].where(order_id: ids, status: "SUCCEEDED").exclude(method: "REWARD")
             .select(:order_id, Sequel[:id].as(:payment_id), Sequel.as(0, :amount))
             .union(refunds, all: true, from_self: false).all.group_by { it[:order_id] }
             .transform_values do |rows|
               { payment_id: rows.filter_map { it[:payment_id] }.min, refunded_minor: rows.sum { it[:amount] } }
             end
  end

  # Order id => the methods it was paid with (WALLET, CARD, PREPAID), whatever
  # part a reward had in it. Read only.
  def methods_by_order(db, order_ids)
    return {} if order_ids.empty?

    db[TABLE].where(order_id: order_ids, status: "SUCCEEDED").exclude(method: "REWARD").select_hash_groups(:order_id, :method)
  end

  # The money these orders were paid with, as [{method:, amount:, fees:}], without what rewards covered. Read only.
  def totals_by_method(db, order_ids)
    return [] if order_ids.empty?

    db[TABLE].where(order_id: order_ids, status: "SUCCEEDED").group(:method)
             .select(:method, Sequel.function(:sum, Sequel[:amount] - :reward_amount).as(:amount),
                     Sequel.function(:sum, :fee).as(:fees))
             .map { it.merge(amount: it[:amount].to_i, fees: it[:fees].to_i) }
  end

  # The platform fee for a payment, in minor units: a share rounded half up
  # plus a fixed part, never more than the payment. merchant is the merchant
  # row, which carries the rates billing gave it; wallet payments have their
  # own rate when one is set.
  def fee_for(amount_minor, merchant, method:)
    bps, fixed = rate_for(merchant, method)
    [share(amount_minor * bps) + fixed, amount_minor].min
  end

  # The fees of an order paid part by card and part from a wallet. The fixed
  # part is charged once, on the card leg, and the shares are rounded
  # together, so an order costs the same however it is split when both
  # methods have one rate.
  def split_fees(card_amount:, wallet_amount:, merchant:)
    return { card: 0, wallet: fee_for(wallet_amount, merchant, method: "WALLET") } if card_amount.zero?

    card_bps, = rate_for(merchant, "CARD")
    wallet_bps, = rate_for(merchant, "WALLET")
    card_share = share(card_amount * card_bps)
    both = share((card_amount * card_bps) + (wallet_amount * wallet_bps))
    { card: fee_for(card_amount, merchant, method: "CARD"), wallet: [both - card_share, wallet_amount].min }
  end

  def rate_for(merchant, method)
    card = [merchant[:fee_bps], merchant[:fee_fixed]]
    return card unless method == "WALLET"

    [merchant[:wallet_fee_bps] || card[0], merchant[:wallet_fee_fixed] || card[1]]
  end

  # Basis-point products to minor units, rounded half up.
  def share(amount_times_bps) = (amount_times_bps + 5_000) / 10_000
  private_class_method :rate_for, :share
end
