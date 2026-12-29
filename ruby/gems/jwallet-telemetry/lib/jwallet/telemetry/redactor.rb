# frozen_string_literal: true

module Jwallet
  module Telemetry
    # The last line of defence for logs and span errors. Code should not log
    # personal data or secrets in the first place; this catches the ones that
    # arrive inside exception messages and third-party output.
    module Redactor
      MASK = "[redacted]"

      # Field names whose value is never written, whatever it holds.
      SENSITIVE_KEYS = /
        passw|secret|token|authorization|cookie|api_?key|signature|
        \A(?:.*_)?(?:email|phone|name|full_name|dob|date_of_birth|address|line1|line2|postal_code|ssn|cvc|cvv|otp|pin|iban)\z|
        card_number|account_number|routing_number|sign_in_code|client_secret
      /xi
      # Names that match above but carry nothing private.
      SAFE_KEYS = %w[service_name event_name].freeze

      PATTERNS = [
        # Stripe and J-Wallet keys, webhook secrets, PaymentIntent client secrets.
        /\b(?:sk|rk|pk|jw)_(?:test|live)_[A-Za-z0-9_]+/,
        %r{\bwhsec_[A-Za-z0-9+/=_]+},
        /\b(?:pi|seti|vs|cs)_[A-Za-z0-9]+_secret_[A-Za-z0-9]+/,
        %r{\bBearer\s+[A-Za-z0-9._~+/=-]+}i,
        /\beyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+/,
        # user:password in a URL.
        %r{(?<=://)[^/\s:@]+:[^/\s@]+(?=@)},
        /[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,}/,
        # International phone numbers.
        /(?<![\w.])\+\d[\d\s()-]{7,16}\d\b/
      ].freeze
      PATTERN = Regexp.union(PATTERNS)
      # 13 to 19 digits, optionally grouped: a card number if it passes Luhn.
      CARD = /(?<![\w.-])\d(?:[ -]?\d){12,18}(?![\w-])/
      # Cheap test that lets nearly every log line skip the patterns.
      SUSPECT = /@|_test_|_live_|whsec_|_secret_|bearer|eyJ|\+\d|\d[\d -]{11}\d/i
      MAX_TEXT = 4096

      module_function

      def text(value)
        string = value.to_s
        string = string.scrub("?") unless string.valid_encoding?
        string = "#{string[0, MAX_TEXT]}..." if string.length > MAX_TEXT
        return string unless string.match?(SUSPECT)

        string.gsub(PATTERN, MASK).gsub(CARD) { |digits| luhn?(digits) ? MASK : digits }
      end

      # Any JSON-like value; hash values under a sensitive name are masked whole.
      def value(object)
        case object
        when nil, true, false, Integer, Float then object
        when Hash then object.to_h { |key, item| [key, sensitive?(key) && !item.nil? ? MASK : value(item)] }
        when Array then object.map { |item| value(item) }
        else text(object)
        end
      end

      def sensitive?(key)
        name = key.to_s
        SENSITIVE_KEYS.match?(name) && !SAFE_KEYS.include?(name)
      end

      def luhn?(digits)
        sum = digits.delete("^0-9").reverse.each_char.with_index.sum do |char, index|
          digit = char.to_i
          next digit if index.even?

          doubled = digit * 2
          doubled > 9 ? doubled - 9 : doubled
        end
        (sum % 10).zero?
      end
    end
  end
end
