# frozen_string_literal: true

module Rewards
  # The rewards side of refunding a payment. Two steps around the refund's own
  # journal, which has already moved the reward's part back to the rewards
  # account: initialize locks the member first (core's lock order), settle!
  # gives back the reward that was used and takes back what was earned.
  class Return
    GRACE_DAYS = 30

    def initialize(db, visit:, member:)
      @db = db
      @visit = visit
      @member = member
      @credit = member[:credit]
      @stamps = member[:stamps]
    end

    # money: what this refund returns to the balance. reward: what it returns
    # to the buyer's credit.
    def settle!(refund_id:, money:, reward:)
      refunded = @visit[:refunded] + money
      @visit_changes = { refunded:, restored: @visit[:restored] + reward }
      @credit += reward
      take_back(@visit[:paid] - refunded) unless forgotten?
      @db[VISITS].where(payment_id: @visit[:payment_id]).update(@visit_changes)
      save(refund_id, reward)
    end

    private

    # Stamps and credit from before they last ran out are gone already.
    def forgotten? = @member[:reset_at] && @visit[:created_at] <= @member[:reset_at]

    def take_back(kept)
      program = @visit[:program_id] && Programs.find(@db, @visit[:program_id]) or return
      earns = Terms.earns?(program, kept)
      if program[:kind] == "CASHBACK"
        take_from(@visit, (@visit[:earned] - @visit[:taken_back]) - (earns ? Terms.cashback(program, kept) : 0))
      elsif @visit[:stamps] == 1 && !earns
        @visit_changes[:stamps] = 0
        take_stamp
      end
    end

    # A stamp that already helped to fill a card reopens the latest full one.
    def take_stamp
      return @stamps -= 1 if @stamps.positive?

      filled = last_filled_card or return
      take_from(filled, filled[:earned])
      @stamps = Programs.stamps_needed(Programs.find(@db, filled[:program_id])) - 1
    end

    def last_filled_card
      scope = @db[VISITS].join(PROGRAMS, { id: :program_id }, table_alias: :p)
                         .where(member_id: @member[:id], taken_back: 0, kind: "STAMPS").exclude(earned: 0)
      scope = scope.where(Sequel[:visits][:created_at] > @member[:reset_at]) if @member[:reset_at]
      scope.reverse(Sequel[:visits][:created_at]).select_all(:visits).first
    end

    def take_from(visit, amount)
      return unless amount.positive?

      @credit -= amount
      if visit[:payment_id] == @visit[:payment_id]
        @visit_changes[:taken_back] = @visit[:taken_back] + amount
      else
        @db[VISITS].where(payment_id: visit[:payment_id]).update(taken_back: Sequel[:taken_back] + amount)
      end
    end

    # The refund's journal put `reward` in the rewards account; this moves the
    # difference to what the buyer's credit now needs.
    def save(refund_id, reward)
      changes = { credit: @credit, stamps: @stamps }
      # A returned reward is worth having back only with time to use it.
      changes[:expires_at] = Sequel.lit("GREATEST(expires_at, now() + ?::INTERVAL)", "#{GRACE_DAYS} days") if reward.positive?
      write = @db[MEMBERS].where(id: @member[:id]).update_sql(changes)
      amount = Members.backing(@credit) - Members.backing(@member[:credit]) - reward
      return @db.run(write) if amount.zero?

      Members.post(@db, @member, kind: "reward_taken_back", amount:, reference_type: "payments.refund",
                                 reference_id: refund_id) { write }
    end
  end
end
