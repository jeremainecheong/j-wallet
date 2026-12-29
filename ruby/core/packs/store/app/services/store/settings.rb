# frozen_string_literal: true

require "date"
require "json"

module Store
  # Checks what a shop typed about its store.
  module Settings
    SLUG = /\A[a-z0-9](?:-?[a-z0-9]){2,39}\z/
    TEXTS = { about: 600, address: 200, pickup_note: 280 }.freeze
    SLOTS = [5, 10, 15, 30, 60].freeze
    NUMBERS = { prep_minutes: 0..MAX_PREP, days_ahead: 0..14, slot_limit: 1..1000 }.freeze
    MAX_RANGES = 3
    MAX_CLOSED_DATES = 60
    MIDNIGHT = 24 * 60

    module_function

    def check!(db, merchant_id, given)
      given.to_h { |field, value| [field, field!(db, merchant_id, field, value)] }
    end

    def field!(db, merchant_id, field, value)
      return text!(field, value) if TEXTS.key?(field)
      return number!(field, value) if NUMBERS.key?(field)

      case field
      when :slug then slug!(value)
      when :published then value == true
      when :slot_minutes then slot!(value)
      when :hours then json(hours!(value))
      when :closed_dates then json(dates!(value))
      when :photo_id then photo!(db, merchant_id, value)
      when :location_id then location!(db, merchant_id, value)
      else raise ArgumentError, "unknown field #{field}"
      end
    end

    # Customers must never arrive at a store with nothing to buy or no way to get it.
    def publishable!(db, store)
      invalid!("choose at least one item to sell online first") if Catalog.online(db, store[:merchant_id]).empty?
      invalid!("say when the store is open first") if store[:hours].values.all?(&:empty?)
      return unless store[:address].empty? && store[:location_id].nil?

      invalid!("say where customers pick up their orders first")
    end

    # The shop's name as an address, with a number when it is taken.
    def free_slug(db, name)
      base = name.to_s.unicode_normalize(:nfkd).downcase.gsub(/[^a-z0-9]+/, "-").gsub(/\A-+|-+\z/, "")
      base = base[0, 34].delete_suffix("-")
      base = "shop-#{base}".delete_suffix("-") if base.length < 3
      return base unless taken?(db, base)

      (2..).lazy.map { "#{base}-#{it}" }.find { !taken?(db, it) }
    end

    def taken?(db, slug) = !db[STORES].where(slug:).empty?

    def slug!(value)
      value = value.to_s.strip.downcase
      SLUG.match?(value) ? value : invalid!("the address takes 3 to 40 letters, numbers and single dashes")
    end

    # Line breaks stay: these are read as paragraphs.
    def text!(field, value)
      text = value.to_s.gsub("\r\n", "\n")
      text = text.gsub(/[[:cntrl:]&&[^\n]]|\p{Bidi_Control}/, " ").squeeze(" ").gsub(/\n{3,}/, "\n\n").strip
      text.length > TEXTS[field] ? invalid!("#{field} must be at most #{TEXTS[field]} characters") : text
    end

    def number!(field, value)
      return value if value.nil? && field == :slot_limit
      return value if value.is_a?(Integer) && NUMBERS[field].cover?(value)

      invalid!("#{field} must be between #{NUMBERS[field].min} and #{NUMBERS[field].max}")
    end

    def slot!(value) = SLOTS.include?(value) ? value : invalid!("slot_minutes must be one of #{SLOTS.join(', ')}")
    def location!(db, merchant_id, id) = id.empty? ? nil : Locations.find!(db, merchant_id:, id:)[:id]

    # {"mon" => [[480, 1020]]}, each day's ranges in order and apart.
    def hours!(value)
      value.to_h do |day, ranges|
        invalid!("#{day} is not a day") unless Calendar::DAYS.include?(day)
        ranges = ranges.sort
        ends = ranges.flatten
        fine = ranges.size <= MAX_RANGES && ends.all?(Integer) && ends == ends.uniq.sort && ends.all? { it.between?(0, MIDNIGHT) }
        fine ? [day, ranges] : invalid!("opening hours must close after they open and not overlap")
      end
    end

    def dates!(value)
      invalid!("at most #{MAX_CLOSED_DATES} closed dates") if value.size > MAX_CLOSED_DATES
      value.map { Date.iso8601(it).iso8601 }.uniq.sort
    rescue Date::Error
      invalid!("closed dates look like 2027-01-31")
    end

    def photo!(db, merchant_id, id)
      return if id.empty?

      Catalog::Photos.owned?(db, merchant_id:, id:) ? id : invalid!("photo #{id} not found")
    end

    def json(value) = Sequel.cast(JSON.generate(value), :jsonb)
    def invalid!(message) = raise(InvalidRequest, message)
    private_class_method :field!, :taken?, :slug!, :slot!, :location!, :text!, :number!, :hours!, :dates!, :photo!, :json,
                         :invalid!
  end
end
