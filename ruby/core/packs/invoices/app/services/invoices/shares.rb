# frozen_string_literal: true

module Invoices
  # Which lines, and which tax, one payment of an invoice covers. A payment
  # covers an equal share of whatever is left of each line, and the one that
  # pays the rest takes all of it, so the orders of a paid invoice add up to
  # its lines and its tax exactly.
  module Shares
    module_function

    # lines: what an order for the whole invoice would have. earlier: the
    # amounts paid before, oldest first. Returns the lines of a payment of amount.
    def of(lines, earlier, amount)
      left = earlier.reduce(lines) do |rest, paid|
        rest.zip(take(rest, paid)).map { |line, taken| line.merge(less(line, taken)) }
      end
      take(left, amount).reject { it[:amount].zero? }
    end

    def take(lines, amount)
      lines.zip(split(amount, lines.map { it[:amount] })).map do |line, part|
        tax = part == line[:amount] ? line[:tax] : ((line[:tax] * part * 2) + line[:amount]) / (line[:amount] * 2)
        line.merge(amount: part, tax:)
      end
    end

    def less(line, taken) = %i[amount tax].to_h { [it, line[it] - taken[it]] }

    # Divides amount in proportion to weights, in whole cents, never more than
    # the weight itself. The cents lost to rounding go to the largest remainders.
    def split(amount, weights)
      sum = weights.sum
      parts = weights.map { |weight| (amount * weight).divmod(sum) }
      shares = parts.map(&:first)
      order = parts.each_index.sort_by { |i| [-parts[i].last, i] }
      order.first(amount - shares.sum).each { |i| shares[i] += 1 }
      shares
    end
    private_class_method :take, :less, :split
  end
end
