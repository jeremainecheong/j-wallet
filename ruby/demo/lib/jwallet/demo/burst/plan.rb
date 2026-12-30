# frozen_string_literal: true

module Jwallet
  module Demo
    class Burst
      # Who pays whom how much, and what goes wrong on the way:
      #   none   nothing does
      #   lost   every fourth answer is lost, so the payment is sent again
      #   rush   everybody pays the same person
      #   broke  people send more than they have
      module Plan
        TROUBLES = %w[none lost rush broke].freeze
        SIZES = [100, 250, 500].freeze
        LOST = 0.25

        # lost: how many answers get lost before one arrives. twice: the first two copies leave together.
        Payment = Data.define(:number, :from, :to, :amount, :lost, :twice)

        module_function

        def draw(size, trouble, rng: Random.new, people: People::NAMES.size)
          popular = rng.rand(people)
          Array.new(size) do |number|
            to = trouble == "rush" ? popular : rng.rand(people)
            from = (to + rng.rand(1...people)) % people
            lost = trouble == "lost" && rng.rand < LOST ? rng.rand(1..2) : 0
            Payment.new(number:, from:, to:, amount: amount(trouble, rng), lost:, twice: lost.positive? && rng.rand < 0.4)
          end
        end

        def amount(trouble, rng)
          trouble == "broke" ? rng.rand(25_00..90_00) : rng.rand(5..1_50)
        end
      end
    end
  end
end
