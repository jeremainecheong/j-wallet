# frozen_string_literal: true

module Rewards
  # What someone earned by paying without an account, until it belongs to one.
  # Locks: visit (exclusive) -> reward member (exclusive) -> ledger balances.
  class Claims
    OPEN = Sequel.lit("member_id IS NULL AND claim_until > now()")

    def initialize(db)
      @db = db
    end

    def preview(order_id)
      visit = visit_of(order_id).where(OPEN).first or return
      program = Programs.find(@db, visit[:program_id])
      kept = visit[:paid] - visit[:refunded] - visit[:disputed]
      return unless Terms.earns?(program, kept)

      cashback = program[:kind] == "CASHBACK"
      { "merchant_id" => visit[:merchant_id], "merchant_name" => Merchants.find!(@db, visit[:merchant_id])[:name],
        "program" => program, "earned" => cashback ? Terms.cashback(program, kept) : 0,
        "stamps_earned" => cashback ? 0 : 1, "claim_until" => visit[:claim_until] }
    end

    def claim(order_id, buyer_id)
      raise InvalidRequest, "buyer_id must be a UUID" unless Jwallet::Shared::Ids.uuid?(buyer_id)

      Jwallet::Shared::Db.transaction(@db) do
        visit = visit_of(order_id).for_update.first
        next if visit && owner(visit) == buyer_id

        open!(visit)
        give(visit, buyer_id)
      end
      Rewards.earned_by(@db, order_id:, buyer_id:)
    end

    def keep_for(order_id, email)
      email = BuyerAccounts.normalize_email(email)
      account = begin
        BuyerAccounts.find_by_email!(@db, email)
      rescue BuyerAccounts::NotFound
        nil
      end
      Jwallet::Shared::Db.transaction(@db) do
        visit = visit_of(order_id).for_update.first
        # Pressed twice, with an account behind the address.
        next if account && visit && owner(visit) == account["buyer_id"]

        open!(visit)
        account ? give(visit, account["buyer_id"]) : @db[VISITS].where(payment_id: visit[:payment_id]).update(claim_email: email)
        tell(visit, order_id, email, account)
      end
      nil
    end

    def claim_kept(buyer_id, email)
      email = BuyerAccounts.normalize_email(email)
      ids = @db[VISITS].where(claim_email: email).where(OPEN).order(:created_at).select_map(:payment_id)
      ids.count do |payment_id|
        Jwallet::Shared::Db.transaction(@db) do
          visit = @db[VISITS].where(payment_id:, claim_email: email).where(OPEN).for_update.first
          visit && give(visit, buyer_id)
        end
      end
    end

    private

    def visit_of(order_id)
      raise InvalidRequest, "order_id must be a UUID" unless Jwallet::Shared::Ids.uuid?(order_id)

      @db[VISITS].where(payment_id: @db[PAYMENTS].where(order_id:, status: "SUCCEEDED").select(:id))
    end

    def owner(visit) = visit[:member_id] && @db[MEMBERS].where(id: visit[:member_id]).get(:buyer_id)

    def open!(visit)
      return if visit && visit[:member_id].nil? && visit[:claim_until] && visit[:claim_until] > Time.now

      raise NotClaimable, "there is no reward to claim here"
    end

    def give(visit, buyer_id)
      program = Programs.find(@db, visit[:program_id])
      member = Members.lock!(@db, visit[:merchant_id], buyer_id, program[:currency])
      Visit.new(@db, merchant_id: visit[:merchant_id], program:, member:).claim!(visit)
    end

    def tell(visit, order_id, email, account)
      program = Programs.find(@db, visit[:program_id])
      Jwallet::Mailer.enqueue(@db, template: "reward_kept", to: email, dedupe_key: "reward_kept/#{order_id}/#{email}",
                                   owner: account && "buyer:#{account['buyer_id']}",
                                   data: { merchant: Merchants.find!(@db, visit[:merchant_id])[:name], kind: program[:kind],
                                           currency: program[:currency], every: program[:every],
                                           earned_minor: program[:kind] == "CASHBACK" ? Terms.cashback(program, visit[:paid] - visit[:refunded] - visit[:disputed]) : 0,
                                           days: account ? nil : CLAIM_DAYS })
    end
  end
end
