# frozen_string_literal: true

require "date"
require "json"

module Invoices
  # What a shop wrote, checked and priced. Used while it is a draft; from
  # sending on, the stored result is never worked out again.
  module Draft
    MAX_LINES = 100
    MAX_NAME = 200
    MAX_ADDRESS = 300
    MAX_NOTE = 1_000
    MAX_DAYS = 365
    # How long a quote is open when the shop does not say.
    QUOTE_DAYS = 30
    # Whole or with up to two decimals: 3, 1.5, 0.25.
    QUANTITY = /\A\d{1,6}(\.\d{1,2})?\z/
    # Of a stored line, what the shop typed.
    WRITTEN = %i[name quantity price tax_rate_id].freeze
    HIDDEN = /[\p{Cc}\p{Bidi_Control}]/

    module_function

    # The columns for these fields:
    #   customer_name, customer_email, customer_address, note
    #   lines          [{name:, quantity: "1.5", price: minor units, tax_rate_id: nil}]
    #   deposit        minor units, nil for none
    #   part_payments  true or false
    #   due_on         "2027-01-31", or empty for due_days from now; for a quote the last day to accept it
    #   due_days       days to pay; for a quote, once accepted
    #   remind         true or false
    def values!(db, merchant, kind, fields)
      quote = kind == "QUOTE"
      priced = price(db, merchant, fields.fetch(:lines))
      due_days = days!(fields[:due_days]) if quote
      {
        customer_name: name!("customer name", fields[:customer_name]), customer_email: email!(fields[:customer_email]),
        customer_address: lines_of_text!("customer address", fields[:customer_address], MAX_ADDRESS),
        note: lines_of_text!("note", fields[:note], MAX_NOTE), **columns(priced), deposit: deposit!(fields[:deposit], priced),
        part_payments: fields.fetch(:part_payments, false), due_days:,
        due_on: due_on!(db, merchant, fields[:due_on], quote ? QUOTE_DAYS : fields[:due_days]),
        remind: fields.fetch(:remind, true)
      }
    end

    # The stored lines priced again, for the moment a draft is sent.
    def reprice!(db, merchant, row)
      lines = row[:lines].map { |line| WRITTEN.to_h { [it, line[it.to_s]] } }
      priced = price(db, merchant, lines)
      deposit!(row[:deposit], priced)
      columns(priced)
    end

    # {lines:, taxes:, subtotal:, tax:, total:, tax_inclusive:}
    def price(db, merchant, lines)
      raise InvalidRequest, "add between 1 and #{MAX_LINES} lines" unless lines.size.between?(1, MAX_LINES)

      typed = lines.map { line!(it) }
      quote = Tax.quote(db, merchant:, lines: typed.map { it.slice(:name, :quantity, :amount, :tax_rate_id) })
      total = quote.fetch(:total)
      unless total.between?(MIN_AMOUNT, MAX_TOTAL)
        raise InvalidRequest, "the total must be between #{MIN_AMOUNT} and #{MAX_TOTAL}"
      end

      { **quote.slice(:subtotal, :tax, :total, :taxes), tax_inclusive: merchant[:tax_inclusive],
                                                        lines: typed.zip(quote.fetch(:lines)).map do |line, taxed|
                                                          stored(line, taxed)
                                                        end }
    end

    # listed: price times quantity, as the shop's prices are. amount: what the customer pays for it, tax included.
    def stored(line, taxed)
      { "name" => line[:label], "quantity" => line[:typed_quantity], "price" => line[:price], "listed" => line[:amount],
        "tax_rate_id" => line[:tax_rate_id], "amount" => taxed[:amount], "tax" => taxed[:tax], "sold_as" => taxed }
    end

    def columns(priced)
      { **priced, lines: json(priced[:lines]), taxes: json(priced[:taxes]) }
    end

    # Tax and reports count whole things, so 1.5 hours of work is one line of "Work (1.5)".
    def line!(line)
      label = name!("line", line[:name])
      quantity = line[:quantity].to_s.strip
      raise InvalidRequest, "a quantity must be a number like 3 or 1.5" unless QUANTITY.match?(quantity)

      hundredths = (quantity.to_r * 100).to_i
      raise InvalidRequest, "a quantity must be more than zero" if hundredths.zero?

      price = line[:price]
      raise InvalidRequest, "a price must be between 0 and #{MAX_TOTAL}" unless price.is_a?(Integer) && price.between?(0,
                                                                                                                       MAX_TOTAL)

      whole = (hundredths % 100).zero?
      { label:, name: whole ? label : "#{label} (#{quantity})", quantity: whole ? hundredths / 100 : 1,
        typed_quantity: whole ? (hundredths / 100).to_s : quantity, price:, amount: ((price * hundredths) + 50) / 100,
        tax_rate_id: line[:tax_rate_id].to_s.empty? ? nil : line[:tax_rate_id] }
    end

    def deposit!(deposit, priced)
      return if deposit.to_i.zero?
      # Both the deposit and the rest have to be amounts a card can pay.
      return deposit if deposit.between?(MIN_AMOUNT, priced[:total] - MIN_AMOUNT)

      raise InvalidRequest, "the deposit must be between #{MIN_AMOUNT} and #{priced[:total] - MIN_AMOUNT}"
    end

    def days!(days)
      return days if days.is_a?(Integer) && days.between?(0, MAX_DAYS)

      raise InvalidRequest, "due_days must be between 0 and #{MAX_DAYS}"
    end

    # A day, or this many days from now when none is given.
    def due_on!(db, merchant, text, days)
      return date!(text) unless text.to_s.empty?

      Invoices.today(db, merchant) + days!(days || Invoices.settings(db, merchant_id: merchant[:id])[:due_days])
    end

    def date!(text)
      Date.iso8601(text.to_s)
    rescue Date::Error
      raise InvalidRequest, "due_on must be a date like 2027-01-31"
    end

    # A day someone can still act on.
    def day!(text, from:)
      day = date!(text)
      return day if day.between?(from, from + MAX_DAYS)

      raise InvalidRequest, "the date must be today or later, and within a year"
    end

    def email!(text)
      email = text.to_s.strip.downcase
      return email if email.empty? || Jwallet::Mailer::Queue.address?(email)

      raise InvalidRequest, "#{email[0, 80]} is not an email address"
    end

    # One line of plain text.
    def name!(what, text)
      name = text.to_s.gsub(HIDDEN, " ").squeeze(" ").strip
      raise InvalidRequest, "#{what} is required" if name.empty?
      raise InvalidRequest, "#{what} must be at most #{MAX_NAME} characters" if name.length > MAX_NAME

      name
    end

    # Text that may run over several lines.
    def lines_of_text!(what, text, most)
      text = text.to_s.lines.map { it.gsub(HIDDEN, " ").strip }.join("\n").squeeze("\n").strip
      return text if text.length <= most

      raise InvalidRequest, "#{what} must be at most #{most} characters"
    end

    def json(value) = Sequel.cast(JSON.generate(value), :jsonb)
    private_class_method :price, :stored, :columns, :line!, :deposit!, :days!, :due_on!, :date!, :email!, :json
  end
end
