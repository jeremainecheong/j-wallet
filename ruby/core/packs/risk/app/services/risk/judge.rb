# frozen_string_literal: true

module Risk
  # Decides. Most particular first: what staff or the shop said about these
  # very people, then the rules staff wrote, then the score.
  module Judge
    HOLD_AT = 60
    BLOCK_AT = 90
    # What a shop's own setting does to the score of payments to it.
    STRICTNESS = { "RELAXED" => -20, "STANDARD" => 0, "STRICT" => 20 }.freeze

    module_function

    # rules: CustomRules.
    def call(attempt, picture, signals, rules: [])
      listed(attempt, picture, signals) || declined_before(picture) || shop_limit(attempt, picture) ||
        custom(attempt, signals, rules) || scored(attempt, picture, signals)
    end

    def listed(attempt, picture, signals)
      blocked = picture.entries.find { it["treatment"] == "BLOCK" }
      return Verdict.for_reason("BLOCK", "blocked_list", "This #{word(blocked)} is on the blocked list", score: 100) if blocked

      trusted = picture.entries.find { it["treatment"] == "TRUST" && it["value"] == trusted_as(attempt) } or return
      # Trust is in the person, and a new browser may be somebody else.
      return if signals["new_device"]

      Verdict.for_reason("ALLOW", "trusted_list", "This #{word(trusted)} is on the trusted list", score: 0)
    end

    # Whoever acts. Trusting a shop says nothing about who pays there, nor
    # trusting a person about who sends to them.
    def trusted_as(attempt) = attempt.operation == "payout" ? attempt.merchant_id : attempt.buyer_id
    def word(entry) = Entries::WORDS.fetch(entry["kind"])

    def declined_before(picture)
      return unless picture.declined_before

      Verdict.for_reason("BLOCK", "declined_before", "Staff said no to the same thing in the last 30 days", score: 100)
    end

    def shop_limit(attempt, picture)
      return unless attempt.guest? && picture.guest_limit && attempt.amount > picture.guest_limit

      Verdict.for_reason("BLOCK", "shop_guest_limit", "Over what the shop takes without an account",
                         score: 50).with(sign_in: true)
    end

    def custom(attempt, signals, rules)
      fired = rules.select { it.operation == attempt.operation && it.fires?(signals) }
      rule = %w[BLOCK HOLD ALLOW].filter_map { |action| fired.find { it.action == action } }.first or return
      Verdict.for_reason(rule.action, "custom:#{rule.id}", rule.name,
                         score: { "BLOCK" => 100, "HOLD" => 75, "ALLOW" => 0 }[rule.action])
    end

    def scored(attempt, picture, signals)
      fired = Rules.firing(attempt.operation, signals)
      points = fired.sum { |rule, _| rule.points }
      points += STRICTNESS.fetch(picture.strictness, 0) if points.positive? && attempt.payment?
      score = points.clamp(0, 100)
      reasons = fired.map { |rule, text| { "rule" => rule.id, "points" => rule.points, "text" => text } }
      Verdict.of(action_for(attempt, score), score:, reasons:, sign_in: attempt.guest? && score >= BLOCK_AT)
    end

    def action_for(attempt, score)
      return "BLOCK" if score >= BLOCK_AT && attempt.payment?

      score >= HOLD_AT ? "HOLD" : "ALLOW"
    end
  end
end
