# frozen_string_literal: true

module Discounts
  # What a code takes off, and which terms a shop may set.
  module Terms
    KINDS = %w[PERCENT AMOUNT].freeze
    CODE = /\A[A-Z0-9][A-Z0-9-]{2,19}\z/
    NAMES = %i[code kind currency percent_bps amount min_spend max_uses once_per_customer expires_at].freeze
    # What is left to pay: the least a card can be charged.
    FLOOR = 50
    MAX_AMOUNT = 1_000_000
    MAX_USES = 1_000_000

    module_function

    def tidy(code) = code.to_s.gsub(/\s/, "").upcase

    # What the code takes off a price (tip left out). Refused when the order is
    # too small for it.
    def off!(discount, price)
      if price < discount[:min_spend]
        raise Refused.new("the order must come to at least #{discount[:min_spend]}", code: "discount_min_spend")
      end

      asked = discount[:kind] == "PERCENT" ? price * discount[:percent_bps] / 10_000 : discount[:amount]
      off = [asked, price - FLOOR].min
      raise Refused.new("nothing to take off", code: "discount_too_small") unless off.positive?

      off
    end

    def check!(terms)
      terms = NAMES.to_h { [it, terms[it]] }
      terms[:code] = tidy(terms[:code])
      raise InvalidRequest, "code must be 3 to 20 letters, digits or dashes" unless terms[:code].match?(CODE)
      raise InvalidRequest, "kind must be one of #{KINDS.join(', ')}" unless KINDS.include?(terms[:kind])
      raise InvalidRequest, "currency must be a three-letter ISO code" unless terms[:currency].to_s.match?(/\A[A-Z]{3}\z/)

      terms[:once_per_customer] = terms[:once_per_customer] == true
      within!(terms, :min_spend, 0..MAX_AMOUNT)
      within!(terms, :max_uses, 1..MAX_USES) if terms[:max_uses]
      check_expiry!(terms[:expires_at])
      value!(terms)
    end

    def value!(terms)
      if terms[:kind] == "PERCENT"
        within!(terms, :percent_bps, 100..9_000)
        terms.merge(amount: nil)
      else
        within!(terms, :amount, 1..MAX_AMOUNT)
        terms.merge(percent_bps: nil)
      end
    end

    def check_expiry!(time)
      return if time.nil? || time.between?(Time.now, Time.now + (5 * 366 * 86_400))

      raise InvalidRequest, "expires_at must be in the future, within five years"
    end

    def within!(terms, name, range)
      return if terms[name].is_a?(Integer) && range.cover?(terms[name])

      raise InvalidRequest, "#{name} must be between #{range.min} and #{range.max}"
    end
    private_class_method :value!, :check_expiry!, :within!
  end
end
