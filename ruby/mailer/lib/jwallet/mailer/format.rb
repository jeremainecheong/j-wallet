# frozen_string_literal: true

require "time"

module Jwallet
  module Mailer
    # Money and dates as people read them.
    module Format
      SYMBOLS = { "USD" => "$", "EUR" => "€", "GBP" => "£", "JPY" => "¥", "SGD" => "S$", "AUD" => "A$", "CAD" => "CA$",
                  "HKD" => "HK$", "INR" => "₹", "KRW" => "₩" }.freeze
      # Minor units per ISO 4217, where it is not 2.
      DIGITS = { "JPY" => 0, "KRW" => 0, "VND" => 0, "CLP" => 0, "ISK" => 0, "XAF" => 0, "XOF" => 0, "UGX" => 0,
                 "BHD" => 3, "KWD" => 3, "JOD" => 3, "OMR" => 3, "TND" => 3 }.freeze
      BRANDS = { "visa" => "Visa", "mastercard" => "Mastercard", "amex" => "American Express", "discover" => "Discover",
                 "jcb" => "JCB", "unionpay" => "UnionPay", "diners" => "Diners Club" }.freeze

      module_function

      # Integer arithmetic only: 123456, "USD" is "$1,234.56".
      def money(amount_minor, currency)
        digits = DIGITS.fetch(currency, 2)
        whole, fraction = amount_minor.abs.divmod(10**digits)
        number = whole.to_s.gsub(/(\d)(?=(\d{3})+\z)/, '\1,')
        number = "#{number}.#{fraction.to_s.rjust(digits, '0')}" if digits.positive?
        symbol = SYMBOLS.fetch(currency) { "#{currency} " }
        "#{'-' if amount_minor.negative?}#{symbol}#{number}"
      end

      # 88750 parts per million is "8.875%".
      def percent(ppm) = "#{ppm / 10_000}#{format('.%04d', ppm % 10_000).sub(/\.?0+\z/, '')}%"

      # Nobody has told us their time zone, so times say UTC.
      def time(value) = parse(value).strftime("%-d %B %Y, %H:%M UTC")
      def date(value) = parse(value).strftime("%-d %B %Y")

      def card(brand, last4)
        return "Card" if last4.to_s.empty?

        "#{BRANDS.fetch(brand.to_s, 'Card')} ending #{last4}"
      end

      def bank(name, last4) = "#{name} ending #{last4}"

      # A short number people can quote, from an id.
      def reference(id) = "JW-#{id.to_s.delete('-')[0, 8].upcase}"

      def parse(value) = (value.is_a?(Time) ? value : Time.parse(value.to_s)).utc
      private_class_method :parse
    end
  end
end
