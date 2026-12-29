# frozen_string_literal: true

require "json"
require "securerandom"

module Risk
  # Writing the rules staff add to the built-in ones, and trying one on what
  # the checks saw lately before it is switched on.
  module StaffRules
    TABLE = Sequel[:risk][:rules]
    ACTIONS = %w[ALLOW HOLD BLOCK].freeze
    MAX_CONDITIONS = 5
    MAX_NAME = 80
    MAX_RULES = 50
    # How far back a rule is tried, and on how many checks at most.
    TRY_DAYS = 30
    TRY_MOST = 20_000

    class Invalid < StandardError; end

    # matched_amount in minor units; the demo and the shops here use one currency.
    Trial = Data.define(:checked, :matched, :matched_amount, :fraud, :unchanged)

    class << self
      # conditions: [{"signal", "op", "value"}]. Returns the id. Checks follow
      # it within a few seconds.
      def add(db, by:, **rule)
        rule = valid!(**rule)
        Jwallet::Shared::Db.require_transaction!(db)
        full = db[TABLE].where(removed_at: nil).count >= MAX_RULES
        raise Invalid, "there are #{MAX_RULES} rules already; remove one first" if full

        SecureRandom.uuid.tap do |id|
          db[TABLE].insert(id:, **rule, conditions: Sequel.cast(JSON.generate(rule[:conditions]), :jsonb), created_by: by)
        end
      end

      # Returns the rule, or nil when there is no such one any more.
      def remove(db, id, by:)
        db[TABLE].where(id:, removed_at: nil).returning.update(removed_by: by, removed_at: Sequel.function(:now)).first
      end

      def try(db, **rule)
        rule = valid!(**rule)
        tested = CustomRules::Rule.new(id: nil, **rule)
        seen = recent(db, rule[:operation])
        matched = seen.select { tested.fires?(facts(it)) }
        Trial.new(checked: seen.size, matched: matched.size, matched_amount: matched.sum { it[:amount] },
                  fraud: matched.count { it[:fraud] }, unchanged: matched.count { it[:action] == rule[:action] })
      end

      def valid!(name:, operation:, conditions:, action:)
        name = name.to_s.strip
        raise Invalid, "give the rule a name of at most #{MAX_NAME} characters" if name.empty? || name.length > MAX_NAME
        raise Invalid, "unknown operation #{operation}" unless OPERATIONS.include?(operation)
        raise Invalid, "unknown action #{action}" unless ACTIONS.include?(action)
        raise Invalid, "a rule has 1 to #{MAX_CONDITIONS} conditions" unless conditions.size.between?(1, MAX_CONDITIONS)

        { name:, operation:, action:, conditions: conditions.map { condition(it) } }
      end

      private

      def condition(given)
        signal, op, value = given.values_at("signal", "op", "value")
        unit = Signals::NAMES.dig(signal, 1) or raise Invalid, "unknown fact #{signal}"
        yes_no = unit == "yes_no"
        raise Invalid, "#{signal} is a yes or no" if yes_no != (op == "is")
        raise Invalid, "unknown comparison #{op}" unless CustomRules::OPERATORS.key?(op)
        raise Invalid, "#{signal} needs a number" unless yes_no || (value.is_a?(Numeric) && value.finite? && !value.negative?)

        { "signal" => signal, "op" => op, "value" => yes_no ? [true, 1].include?(value) : whole(value) }
      end

      def whole(number) = number == number.to_i ? number.to_i : number

      def facts(row) = row[:signals].is_a?(String) ? JSON.parse(row[:signals]) : row[:signals]

      # Fraud: the card's owner said so, or staff did.
      def recent(db, operation)
        a = Sequel[:a]
        declined = db[Reviews::TABLE].where(assessment_id: a[:id], status: "DECLINED").select(1).exists
        disputed = Sequel.function(:coalesce, a[:outcome], "") =~ "DISPUTED"
        since = Sequel.lit("now() - ?::INTERVAL", "#{TRY_DAYS} days")
        db[Writer::ASSESSMENTS.as(:a)].where(operation:).where { a[:created_at] > since }.reverse(:created_at).limit(TRY_MOST)
                                      .select(a[:amount], a[:action], a[:signals], Sequel.|(disputed, declined).as(:fraud)).all
      end
    end
  end
end
