# frozen_string_literal: true

module Tax
  # The sum itself. Tax is worked out once for everything sold under one rate
  # and rounded half up, then shared over those lines by the largest remainder,
  # so the lines, the receipt and the tax return all agree to the cent.
  class Quote
    def self.scale(lines, amount)
      raise InvalidRequest, "amount cannot be negative" if amount.negative?

      before = lines.sum { it[:amount] }
      return lines if before == amount
      raise InvalidRequest, "lines that cost nothing cannot be scaled" if before.zero?

      parts = share(amount, lines.map { it[:amount] * amount }, before)
      charge(lines.zip(parts).map { |line, part| line.merge(amount: part, tax: 0) }, inclusive: true)
    end

    # Puts the tax of lines that know their rate into them.
    def self.charge(lines, inclusive:)
      lines.group_by { it.values_at(:tax_rate_id, :tax_name, :tax_ppm) }.each do |(_, name, ppm), taxed|
        next unless name

        per = inclusive ? WHOLE + ppm : WHOLE
        shares = taxed.map { it[:amount] * ppm }
        share(((2 * shares.sum) + per) / (2 * per), shares, per).each_with_index { |tax, i| taxed[i][:tax] = tax }
        taxed.each { it[:amount] += it[:tax] } unless inclusive
      end
      lines
    end

    # shares / per as whole cents that add up to total: each rounded down, then
    # a cent more for those that lost the most, earlier ones first on a tie.
    # Rounding down loses less than a cent each, so one more is always enough.
    def self.share(total, shares, per)
      cents = shares.map { it / per }
      left = total - cents.sum
      shares.each_index.max_by(left) { |i| [shares[i] % per, -i] }.each { cents[it] += 1 }
      cents
    end
    private_class_method :share

    # rates: {rate id => row}, whose default is the shop's default rate.
    def initialize(rates, inclusive:)
      @rates = rates
      @inclusive = inclusive
    end

    def call(lines)
      lines = self.class.charge(lines.map { |line| priced(line) }, inclusive: @inclusive)
      total = lines.sum { it[:amount] }
      tax = lines.sum { it[:tax] }
      { lines:, subtotal: total - tax, tax:, total:, taxes: Tax.summary(lines) }
    end

    private

    def priced(line)
      raise InvalidRequest, "amounts cannot be negative" if line[:amount].negative?

      rate = @rates[line[:tax_rate_id]] unless line[:tax_rate_id] == UNTAXED
      { kind: line[:kind] || "SALE", name: line[:name], detail: line[:detail], product_id: line[:product_id],
        quantity: line[:quantity], amount: line[:amount], tax: 0, tax_rate_id: rate && rate[:id],
        tax_name: rate && rate[:name], tax_ppm: rate && rate[:percent_ppm] }
    end
  end
end
