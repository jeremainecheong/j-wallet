# frozen_string_literal: true

require "json"

# A receipt anybody can check without us: the sealed journals behind a payment
# (LedgerLog), with the lines that are not the reader's own left as hashes.
#
# A read model only. It joins the tables that say who paid whom by SQL instead
# of calling their packs, as Wallet::History does.
module Receipts
  FORMAT = "jwallet-receipt-v1"
  # What a payment takes from whoever pays besides their own wallet: their card, and what they had at the shop.
  # Refunds put it back there.
  PAYERS_PART = %w[stripe_pending prepaid rewards].freeze

  JOURNALS_SQL = <<~SQL
    SELECT journal_id FROM payments.payments WHERE order_id = :order_id AND status = 'SUCCEEDED'
    UNION SELECT r.journal_id FROM payments.payments AS p
           INNER LOOKUP JOIN payments.refunds AS r ON r.payment_id = p.id WHERE p.order_id = :order_id
    UNION SELECT r.resolution_journal_id FROM payments.payments AS p
           INNER LOOKUP JOIN payments.refunds AS r ON r.payment_id = p.id
           WHERE p.order_id = :order_id AND r.resolution_journal_id IS NOT NULL
  SQL
  # The wallet and the buyer behind each of an order's payments.
  PAYERS_SQL = <<~SQL
    SELECT p.wallet_id, COALESCE(p.buyer_id, a.buyer_id, w.owner_id) AS buyer_id
      FROM payments.payments AS p
      LEFT LOOKUP JOIN payments.payment_attempts AS a ON a.id = p.payment_attempt_id
      LEFT LOOKUP JOIN wallet.wallets AS w ON w.id = p.wallet_id
     WHERE p.order_id = :order_id AND p.status = 'SUCCEEDED'
  SQL

  class NotFound < StandardError; end

  module_function

  # For who paid. buyer_id nil: the caller has checked in another way that they did (a guest).
  # Returns the receipt as JSON, or nil while it is not sealed yet, which takes seconds.
  def for_payer(db, order_id:, buyer_id:)
    payers = ids?(order_id, buyer_id) ? db.fetch(PAYERS_SQL, order_id:).all : []
    raise NotFound, "no payment of order #{order_id}" if payers.empty? || (buyer_id && payers.none? { it[:buyer_id] == buyer_id })

    wallets = payers.filter_map { it[:wallet_id] }
    of_order(db, order_id) do |posting|
      PAYERS_PART.include?(posting[:purpose]) || (posting[:owner_type] == "wallet" && wallets.include?(posting[:owner_id]))
    end
  end

  # For the shop: what it got, and what we kept of it. Not whose wallet or card it came from.
  def for_shop(db, order_id:, merchant_id:)
    found = ids?(order_id, merchant_id) && db[Sequel[:orders][:orders]].where(id: order_id, merchant_id:).any?
    raise NotFound, "order #{order_id} not found" unless found

    of_order(db, order_id) { it[:purpose] == "fee_revenue" || (it[:owner_type] == "merchant" && it[:owner_id] == merchant_id) }
  end

  # For any movement of a wallet's balance: its owner's own line of that journal.
  def for_wallet(db, journal_id:, buyer_id:)
    raise NotFound, "journal #{journal_id} not found" unless ids?(journal_id, buyer_id)

    wallets = db[Sequel[:wallet][:wallets]].where(owner_id: buyer_id).select_map(:id)
    mine = ->(posting) { posting[:owner_type] == "wallet" && wallets.include?(posting[:owner_id]) }
    raise NotFound, "journal #{journal_id} not found" unless LedgerLog.touches?(db, journal_id, "wallet", wallets)

    write(*LedgerLog.proofs(db, [journal_id], &mine))
  end

  def ids?(*ids) = ids.compact.all? { Jwallet::Shared::Ids.uuid?(it) }

  def of_order(db, order_id, &) = write(*LedgerLog.proofs(db, db.fetch(JOURNALS_SQL, order_id:).select_map(:journal_id), &))

  # Journals with no line of the reader's (a card refund that has only left the shop) are left out.
  def write(head, proofs)
    entries = proofs.select { |proof| proof.parts.count(&:text) > 1 }.map do |proof|
      { parts: proof.parts.map { part(it) }, index: proof.index, path: proof.path.map { base64(it) } }
    end
    return if entries.empty?

    JSON.generate({ format: FORMAT, entries: entries.sort_by { it[:index] }, checkpoint: head.note,
                    public_key: base64(head.public_key) })
  end

  def part(shown) = shown.text ? { text: shown.text, salt: base64(shown.salt) } : { hash: base64(shown.digest) }
  def base64(bytes) = [bytes].pack("m0")
  private_class_method :ids?, :of_order, :write, :part, :base64
end
