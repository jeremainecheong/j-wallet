# frozen_string_literal: true

# A shop's sales tax: the rates it charges, and how much of a price is tax.
# Rates are in parts per million, so 8.875% is 88_750 and nothing is rounded
# before the sale is added up.
module Tax
  RATES = Sequel[:tax][:rates]
  WHOLE = 1_000_000
  MAX_PPM = 500_000
  MAX_RATES = 20
  MAX_NAME = 40
  MAX_NUMBER = 40
  # tax_rate_id for a line that is never taxed.
  UNTAXED = "none"
  # Control characters can reorder or hide text, and customers read these names.
  HIDDEN = /[\p{Cc}\p{Bidi_Control}]/

  class NotFound < StandardError; end
  class InvalidRequest < StandardError; end

  module_function

  # {rates: [rows], default_rate_id:, inclusive:, number:, time_zone:}
  def settings(db, merchant_id:)
    merchant = Merchants.find!(db, merchant_id)
    { rates: rates(db, merchant[:id]).order(:created_at, :id).all, default_rate_id: merchant[:tax_rate_id],
      inclusive: merchant[:tax_inclusive], number: merchant[:tax_number], time_zone: merchant[:time_zone] }
  end

  # Replaces how the shop charges tax. default_rate_id nil means sales are not
  # taxed unless an item says so. Returns the settings.
  def update(db, merchant_id:, default_rate_id:, inclusive:, number:)
    number = text!(number, "tax number", MAX_NUMBER)
    Jwallet::Shared::Db.transaction(db) do
      merchant = Merchants.find!(db, merchant_id)
      rate = default_rate_id && find!(db, merchant[:id], default_rate_id)
      db[Merchants::TABLE].where(id: merchant[:id]).update(tax_rate_id: rate && rate[:id], tax_inclusive: inclusive,
                                                           tax_number: number)
    end
    settings(db, merchant_id:)
  end

  # Adds a rate, or changes the one with this id from the next sale on. The
  # first one a shop adds becomes its default. Returns the row.
  def save_rate(db, merchant_id:, name:, percent_ppm:, id: nil)
    values = { name: text!(name, "name", MAX_NAME), percent_ppm: percent!(percent_ppm) }
    raise InvalidRequest, "name is required" if values[:name].empty?

    Jwallet::Shared::Db.transaction(db) do
      merchant = Merchants.find!(db, merchant_id)
      next change(db, merchant[:id], id, values) if id

      in_use = rates(db, merchant[:id]).count
      raise InvalidRequest, "a shop has at most #{MAX_RATES} rates" if in_use >= MAX_RATES

      rate = db[RATES].returning.insert(merchant_id: merchant[:id], **values).first
      db[Merchants::TABLE].where(id: merchant[:id]).update(tax_rate_id: rate[:id]) if in_use.zero?
      rate
    end
  end

  # Past sales keep it. Items sold under it go to the shop's default rate.
  def archive_rate(db, merchant_id:, id:)
    Jwallet::Shared::Db.transaction(db) do
      rate = change(db, merchant_id, id, { archived_at: Sequel::CURRENT_TIMESTAMP })
      db[Merchants::TABLE].where(id: rate[:merchant_id], tax_rate_id: rate[:id]).update(tax_rate_id: nil)
      rate
    end
  end

  # What the customer pays for each line, and the tax in it.
  #
  # merchant is the merchant's row. lines are {name:, quantity:, amount:,
  # tax_rate_id:, kind:, detail:, product_id:}: amount is the whole line after
  # discounts, priced the way the shop prices; tax_rate_id nil is the shop's
  # default rate, UNTAXED is no tax; kind is SALE unless given; the last two
  # are optional. inclusive overrides whether the amounts have the tax in them.
  #
  # Returns {lines:, subtotal:, tax:, total:, taxes:}. The lines are ready for
  # Orders; subtotal is without tax and taxes says how much of each rate.
  def quote(db, merchant:, lines:, inclusive: merchant[:tax_inclusive])
    Quote.new(rates_for(db, merchant, lines), inclusive:).call(lines)
  end

  # The same lines at a new total: each keeps its share of the amount, and the
  # tax inside is worked out again at its own rate. For a discount on lines
  # already quoted, or an order that pays part of them.
  def scale(lines, amount:)
    Quote.scale(lines, amount)
  end

  # How much of each rate is in these lines: [{name:, percent_ppm:, amount:}].
  def summary(lines)
    lines.select { it[:tax_name] }.group_by { [it[:tax_name], it[:tax_ppm]] }
         .map { |(name, percent_ppm), taxed| { name:, percent_ppm:, amount: taxed.sum { it[:tax] } } }
  end

  # The merchant's own rate, still in use. Another merchant's is reported as missing.
  def find!(db, merchant_id, id)
    row = rates(db, merchant_id).where(id:).first if [merchant_id, id].all? { Jwallet::Shared::Ids.uuid?(it) }
    row or raise NotFound, "tax rate #{id} not found"
  end

  def rates(db, merchant_id) = db[RATES].where(merchant_id:, archived_at: nil)

  # {rate id => row, nil => the default's row}. A rate archived since an item
  # was given it falls back to the default.
  def rates_for(db, merchant, lines)
    ids = lines.map { it[:tax_rate_id] || merchant[:tax_rate_id] }.compact.uniq - [UNTAXED]
    ids |= [merchant[:tax_rate_id]].compact if ids.any?
    found = ids.empty? ? {} : rates(db, merchant[:id]).where(id: ids).as_hash(:id)
    found.default = found[merchant[:tax_rate_id]]
    found
  end

  def change(db, merchant_id, id, values)
    rate = find!(db, merchant_id, id)
    db[RATES].where(id: rate[:id]).returning.update(values).first
  end

  def text!(value, name, max)
    text = value.to_s.gsub(HIDDEN, " ").squeeze(" ").strip
    raise InvalidRequest, "#{name} must be at most #{max} characters" if text.length > max

    text
  end

  def percent!(ppm)
    return ppm if ppm.is_a?(Integer) && ppm.between?(0, MAX_PPM)

    raise InvalidRequest, "the rate must be between 0 and #{MAX_PPM / 10_000} percent"
  end
  private_class_method :rates, :rates_for, :change, :text!, :percent!
end
