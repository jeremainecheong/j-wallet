# frozen_string_literal: true

module Rewards
  # One payment from a balance at a shop with rewards. The payment asks how
  # much the reward covers (used), then records the visit after its own
  # journal: what it earned and what the shop sets aside for it.
  class Visit
    attr_reader :used

    def initialize(db, merchant_id:, program:, member:, use:)
      raise Changed, "the reward is no longer available" if use > Members.backing(member[:credit])

      @db = db
      @merchant_id = merchant_id
      @program = program
      @member = member
      @used = use
    end

    # paid: what came from the balance. fee_saved: see rewards.visits.
    # Returns what the buyer is told: {"used", "earned", "stamps_earned", "stamps", "credit"}.
    def record!(payment_id:, paid:, fee_saved:)
      outcome = earn(paid)
      after_use = @member[:credit] - used
      credit = after_use + outcome[:earned]
      writes = [member_sql(outcome[:stamps], credit),
                visit_sql(payment_id, paid, fee_saved, outcome)]
      aside = Members.backing(credit) - Members.backing(after_use)
      if aside.zero?
        writes.each { @db.run(it) }
      else
        Members.post(@db, @member, kind: "reward_earned", amount: aside, reference_type: "payments.payment",
                                   reference_id: payment_id) { writes }
      end
      { "used" => used, "earned" => outcome[:earned], "stamps_earned" => outcome[:stamp], "stamps" => outcome[:stamps],
        "credit" => Members.backing(credit) }
    end

    private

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
      changes = { stamps:, credit:, visits: Sequel[:visits] + 1, last_visit_at: Sequel::CURRENT_TIMESTAMP }
      changes[:expires_at] = Sequel.lit("now() + ?::INTERVAL", "#{@program[:expiry_months]} months") if @program
      @db[MEMBERS].where(id: @member[:id]).update_sql(changes)
    end

    def visit_sql(payment_id, paid, fee_saved, outcome)
      @db[VISITS].insert_sql(payment_id:, member_id: @member[:id], merchant_id: @merchant_id,
                             program_id: @program&.fetch(:id), number: @member[:visits] + 1, paid:, used:,
                             stamps: outcome[:stamp], earned: outcome[:earned], fee_saved:)
    end
  end
end
