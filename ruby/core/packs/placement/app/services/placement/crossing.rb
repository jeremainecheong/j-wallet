# frozen_string_literal: true

require "securerandom"

module Placement
  # Pays a shop on another cluster from a wallet at home, once per idempotency
  # key. No transaction spans the two, so the money crosses in three steps:
  #
  #   1. home     the wallet's money goes to the other_cluster account; the
  #               crossing is SENT
  #   2. there    in one transaction, the money arrives and pays the order
  #   3. home     PAID, or the money goes back to the wallet
  #
  # Step 2 decides, and it is an idempotent request whose key is the crossing.
  # Whoever finds a crossing that is still SENT repeats step 2 or settles its
  # key as cancelled, and is told what really happened either way.
  class Crossing
    TABLE = Sequel[:placement][:crossings]
    # Step 2 was called off before it happened.
    class Cancelled < StandardError; end

    class << self
      def start(home, cluster, actor:, key:, order_id:, wallet_id:, reward: 0, expected: nil)
        request = Payments.wallet_request(actor:, key:, order_id:, wallet_id:, reward:)
        answer = Idempotency.answer_to(home, **request, refusals: Payments.wallet_refusals)
        return answer if answer

        order = Orders.find!(cluster.db, order_id)
        risk = Risk.check(operation: "wallet_payment", actor:, key:, order_id:, from_wallet_id: wallet_id)
        due = expected || Orders.due(order)
        row = { id: SecureRandom.uuid, actor:, idem_key: key, cluster: cluster.name, order_id:, wallet_id:,
                merchant_id: order[:merchant_id], amount: due - reward, reward:, due:, currency: order[:currency],
                merchant_name: Merchants.find!(cluster.db, order[:merchant_id])[:name],
                order_reference: order[:merchant_reference],
                fingerprint: Sequel.blob(Idempotency.fingerprint(request[:params])) }
        new(home, row).send_money(risk).pay.tap { risk.record(it["payment_id"]) }
      end

      # Goes on with the payment this key started and never finished, if any.
      def resume(home, actor:, key:)
        row = home[TABLE].where(actor:, idem_key: key, status: "SENT").first or return
        new(home, row).pay
      rescue Merchants::Elsewhere, *Payments.wallet_refusals.keys
        nil # settled; whoever asks next gets the answer from the key
      end

      # Calls off what nobody came back for. Returns how many.
      def settle_old(home, older_than:)
        old = home[TABLE].where(status: "SENT").where { created_at < Time.now - older_than }.order(:created_at)
        # One cluster at a time, so that one which does not answer keeps only its own waiting.
        settled, = Clusters.ask(Clusters.others) do |cluster|
          old.where(cluster: cluster.name).limit(200).all.each { new(home, it).call_off }.size
        end
        settled.sum
      end
    end

    def initialize(home, row)
      @home = home
      @row = row
      @there = Clusters.named(home, row[:cluster]).db
    end

    def send_money(risk)
      deciding { transaction(@home) { debit(risk) } }
      self
    end

    # Steps 2 and 3. Returns the payment as Payments.pay_with_wallet does.
    def pay
      finish(deciding { decide { arrive_and_pay } })
    rescue Merchants::Elsewhere
      # The shop left meanwhile. Whoever sent us looks for it again.
      call_off or raise
    rescue Cancelled
      give_back
      raise Merchants::Elsewhere, @row[:merchant_id]
    end

    # Makes sure step 2 has happened or never will. Returns the payment if it has.
    def call_off
      finish(deciding { decide { raise Cancelled } })
    rescue Cancelled, *refusals.keys
      give_back
      nil
    end

    private

    def refusals = Payments.wallet_refusals

    # A refusal is the answer to the buyer's key, and the money goes back first.
    def deciding
      yield
    rescue *refusals.keys => e
      give_back
      Idempotency.settle(@home, **request, refusals:) { raise e }
    end

    def request
      Payments.wallet_request(actor: @row[:actor], key: @row[:idem_key], **@row.slice(:order_id, :wallet_id, :reward))
    end

    def debit(risk)
      wallet, = Wallet.lock_for_movement!(@home, [@row[:wallet_id]], @row[:currency])
      risk.enforce!(@home, order_id: @row[:order_id], merchant_id: @row[:merchant_id], currency: @row[:currency],
                           amount: @row[:amount] + @row[:reward])
      @home[TABLE].insert(**@row)
      move(@home, "sent_to_other_cluster", from: wallet[:ledger_account_id], to: other(@home))
    rescue Sequel::UniqueConstraintViolation
      # The same request, twice at once: the other copy carries it.
      raise Merchants::Elsewhere, @row[:merchant_id]
    end

    def decide(&)
      Idempotency.settle(@there, actor: "placement", operation: "placement.pay", key: @row[:id],
                                 params: @row.slice(:order_id, :wallet_id, :amount, :reward),
                                 refusals: { Cancelled => %i[message], **refusals }, &)
    end

    def arrive_and_pay
      visitor = Visitors.open!(@there, Clusters.own(@home), [@row[:wallet_id]]).fetch(@row[:wallet_id])
      move(@there, "arrived_from_other_cluster", from: other(@there), to: visitor)
      Payments.pay_with_wallet_within(@there, order_id: @row[:order_id], wallet_id: @row[:wallet_id], reward: @row[:reward],
                                              expected: @row[:due])
    end

    def finish(result)
      transaction(@home) do
        @home[TABLE].where(id: @row[:id], status: "SENT").update(status: "PAID", settled_at: Sequel::CURRENT_TIMESTAMP)
        Idempotency.run(@home, **request, refusals:) { result }
      end
    end

    def give_back
      transaction(@home) do
        ours = @home[TABLE].where(id: @row[:id], status: "SENT")
                           .update(status: "RETURNED", settled_at: Sequel::CURRENT_TIMESTAMP)
        next if ours.zero?

        wallet = Wallet.find!(@home, @row[:wallet_id])[:ledger_account_id]
        move(@home, "returned_from_other_cluster", from: other(@home), to: wallet)
      end
    end

    # A reward may cover all of it: then no money crosses.
    def move(db, kind, from:, to:)
      amount = @row[:amount]
      return if amount.zero?

      Ledger.post(db, kind:, reference_type: "placement.crossing", reference_id: @row[:id], currency: @row[:currency],
                      entries: [[from, -amount], [to, amount]])
    end

    def other(db) = Ledger.platform_account(db, OTHER, @row[:currency])
    def transaction(db, &) = Jwallet::Shared::Db.transaction(db, &)
  end
end
