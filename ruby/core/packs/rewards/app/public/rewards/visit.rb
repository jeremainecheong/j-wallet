# frozen_string_literal: true

module Rewards
  # One paid order at a shop with rewards. The payment asks how much the
  # reward covers (used), then records the visit after its own journals: what
  # it earned and what the shop sets aside for it.
  class Visit
    attr_reader :used

    def initialize(db, merchant_id:, program:, member:, use: 0, held: 0, prepaid: 0)
      raise Changed, "the reward is no longer available" if use > Members.backing(member[:credit])

      @db = db
      @merchant_id = merchant_id
      @program = program
      @member = member
      @use = use
      @held = held
      @used = use + held
      @prepaid = prepaid
    end

    # paid: the money, whatever it came from; the order's prepaid part is added here. fee_saved: see rewards.visits.
    # Returns what the buyer is told: {"used", "earned", "stamps_earned", "stamps", "credit"}.
    def record!(payment_id:, paid:, fee_saved:)
      paid += @prepaid
      outcome = earn(paid)
      after_use = @member[:credit] - @use
      credit = after_use + outcome[:earned]
      visit = { payment_id:, paid:, used:, fee_saved: }
      settle(outcome, credit, after_use, payment_id,
             @db[VISITS].insert_sql(merchant_id: @merchant_id, program_id: @program&.fetch(:id), **visit, **share(outcome)))
      told(outcome, credit)
    end

    # The same for a visit made without an account, now that somebody claims it.
    def claim!(visit)
      outcome = earn(visit[:paid] - visit[:refunded] - visit[:disputed])
      credit = @member[:credit] + outcome[:earned]
      settle(outcome, credit, @member[:credit], visit[:payment_id],
             @db[VISITS].where(payment_id: visit[:payment_id]).update_sql(**share(outcome), claim_until: nil, claim_email: nil))
      told(outcome, credit)
    end

    private

    # Writes the member and the visit, with the journal that sets the difference aside.
    def settle(outcome, credit, before, payment_id, visit_sql)
      writes = [member_sql(outcome[:stamps], credit), visit_sql]
      aside = Members.backing(credit) - Members.backing(before)
      return writes.each { @db.run(it) } if aside.zero?

      Members.post(@db, @member, kind: "reward_earned", amount: aside, reference_type: "payments.payment",
                                 reference_id: payment_id) { writes }
    end

    # The visit's columns that are about this member.
    def share(outcome)
      { member_id: @member[:id], number: @member[:visits] + 1, stamps: outcome[:stamp], earned: outcome[:earned] }
    end

    def told(outcome, credit)
      { "used" => used, "earned" => outcome[:earned], "stamps_earned" => outcome[:stamp], "stamps" => outcome[:stamps],
        "credit" => Members.backing(credit) }
    end

    # What a visit that pays this much earns: {stamp:, stamps: on the card
    # afterwards, earned: minor units}.
    def earn(paid)
      stamps = @member[:stamps]
      nothing = { stamp: 0, stamps:, earned: 0 }
      return nothing unless @program && Terms.earns?(@program, paid)
      return { **nothing, earned: Terms.cashback(@program, paid) } if @program[:kind] == "CASHBACK"

      full = Programs.stamps_needed(@program)
      return { stamp: 1, stamps: stamps + 1, earned: 0 } if stamps + 1 < full

      { stamp: 1, stamps: stamps + 1 - full, earned: @program[:reward_amount] }
    end

    def member_sql(stamps, credit)
      changes = { stamps:, credit:, held: @member[:held] - @held, visits: Sequel[:visits] + 1, last_visit_at: Sequel::CURRENT_TIMESTAMP }
      changes[:expires_at] = Sequel.lit("now() + ?::INTERVAL", "#{@program[:expiry_months]} months") if @program
      @db[MEMBERS].where(id: @member[:id]).update_sql(changes)
    end
  end
end
