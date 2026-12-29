# frozen_string_literal: true

module Rewards
  # The rewards side of an order's money going back, or coming again: a refund,
  # a card refund that failed, a dispute. Two steps around the journal that
  # moves the money: Rewards.return! locks the visit and the member first
  # (core's lock order), then one of the methods below settles the reward.
  #
  # What a visit earned always follows from the money left in it. A visit
  # nobody has claimed only counts that money.
  class Return
    def initialize(db, visit:, member:)
      @db = db
      @visit = visit
      @member = member
      @credit = member&.fetch(:credit)
      @stamps = member&.fetch(:stamps)
    end

    # money: what this refund returns to the balance or card. reward: what it
    # returns to the buyer's credit, which its journal has already moved to the
    # rewards account.
    def settle!(refund_id:, money:, reward:)
      change(["payments.refund", refund_id], refunded: money, reward:)
    end

    # A card refund did not go through: the shop has the money after all.
    def refund_failed!(refund_id:, money:) = change(["payments.refund", refund_id], refunded: -money)

    # The buyer's bank took money back from the shop.
    def disputed!(dispute_id:, amount:)
      change(["dispute", dispute_id], disputed: [amount, left].min)
    end

    # The shop won and has it again.
    def dispute_won!(dispute_id:) = change(["dispute", dispute_id], disputed: -@visit[:disputed])

    private

    # Money still in the visit.
    def left = @visit[:paid] - @visit[:refunded] - @visit[:disputed]

    def change(reference, refunded: 0, disputed: 0, reward: 0)
      @visit_changes = { refunded: @visit[:refunded] + refunded, disputed: @visit[:disputed] + disputed,
                         restored: @visit[:restored] + reward }
      less = refunded + disputed
      if @member
        @credit += reward
        adjust(left - less, less.positive?) unless forgotten?
      end
      @db[VISITS].where(payment_id: @visit[:payment_id]).update(@visit_changes)
      save(reference, reward) if @member
    end

    # Stamps and credit from before they last ran out are gone already.
    def forgotten? = @member[:reset_at] && @visit[:created_at] <= @member[:reset_at]

    def adjust(kept, less)
      program = @visit[:program_id] && Programs.find(@db, @visit[:program_id]) or return
      earns = Terms.earns?(program, kept)
      return adjust_cashback(earns ? Terms.cashback(program, kept) : 0) if program[:kind] == "CASHBACK"

      adjust_stamp(program, earns, less)
    end

    # A refund only ever takes the stamp, and money that comes again only gives it.
    def adjust_stamp(program, earns, less)
      stamped = @visit[:stamps] == 1
      return if stamped == earns || less == earns

      @visit_changes[:stamps] = earns ? 1 : 0
      earns ? give_stamp(program) : take_stamp
    end

    def adjust_cashback(due) = take_from(@visit, @visit[:earned] - @visit[:taken_back] - due)

    # A stamp that already helped to fill a card reopens the latest full one.
    def take_stamp
      return @stamps -= 1 if @stamps.positive?

      filled = last_filled_card or return
      take_from(filled, filled[:reward_amount])
      @stamps = Programs.stamps_needed(Programs.find(@db, filled[:program_id])) - 1
    end

    def give_stamp(program)
      return @stamps += 1 if @stamps + 1 < Programs.stamps_needed(program)

      @stamps = 0
      @credit += program[:reward_amount]
      # The visit may have filled another card already, which later stamps now rest on.
      @visit_changes[:earned] = @visit[:earned] + program[:reward_amount]
    end

    def last_filled_card
      scope = @db[VISITS].join(PROGRAMS, { id: :program_id }, table_alias: :p)
                         .where(member_id: @member[:id], kind: "STAMPS").where { earned > taken_back }
      scope = scope.where(Sequel[:visits][:created_at] > @member[:reset_at]) if @member[:reset_at]
      scope.reverse(Sequel[:visits][:created_at]).select_all(:visits).select_append(:reward_amount).first
    end

    # Gives when the amount is negative.
    def take_from(visit, amount)
      return if amount.zero?

      @credit -= amount
      if visit[:payment_id] == @visit[:payment_id]
        # Claimed after a partial refund, a visit earns more than it first did when that refund bounces.
        taken_back = @visit[:taken_back] + amount
        @visit_changes.merge!(taken_back: [taken_back, 0].max, earned: @visit[:earned] - [taken_back, 0].min)
      else
        @db[VISITS].where(payment_id: visit[:payment_id]).update(taken_back: Sequel[:taken_back] + amount)
      end
    end

    # The refund's journal put `reward` in the rewards account; this moves the
    # difference to what the buyer's credit now needs.
    def save((reference_type, reference_id), reward)
      changes = { credit: @credit, stamps: @stamps }
      changes[:expires_at] = Members.grace if reward.positive?
      write = @db[MEMBERS].where(id: @member[:id]).update_sql(changes)
      amount = Members.backing(@credit) - Members.backing(@member[:credit]) - reward
      return @db.run(write) if amount.zero?

      kind = amount.positive? ? "reward_given_again" : "reward_taken_back"
      Members.post(@db, @member, kind:, amount:, reference_type:, reference_id:) { write }
    end
  end
end
