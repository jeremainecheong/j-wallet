# frozen_string_literal: true

require "securerandom"

# The places a shop sells from. A shop may have none.
module Locations
  TABLE = Sequel[:onboarding][:locations]
  MAX_LOCATIONS = 200
  MAX_NAME = 60
  MAX_ADDRESS = 200
  # Control characters can reorder or hide text, and customers read these.
  HIDDEN = /[\p{Cc}\p{Bidi_Control}]/

  class NotFound < StandardError; end
  class InvalidRequest < StandardError; end

  module_function

  # A shop's open locations, oldest first; with closed, those as well.
  def list(db, merchant_id:, closed: false)
    scope = db[TABLE].where(merchant_id: Merchants.find!(db, merchant_id)[:id]).order(:created_at, :id)
    (closed ? scope : scope.where(archived_at: nil)).all
  end

  # An open location of this shop. Another shop's is reported as missing.
  def find!(db, merchant_id:, id:)
    row = db[TABLE].where(id:, merchant_id:, archived_at: nil).first if uuids?(id, merchant_id)
    row or raise NotFound, "location #{id} not found"
  end

  # Opens a location, or changes the one with this id. Returns the row.
  def save(db, merchant_id:, name:, address: "", id: nil)
    values = { name: text!("name", name, MAX_NAME), address: text!("address", address, MAX_ADDRESS) }
    raise InvalidRequest, "name is required" if values[:name].empty?

    id ? change(db, merchant_id, id, values) : add(db, merchant_id, values)
  rescue Sequel::UniqueConstraintViolation
    raise InvalidRequest, "you already have a location called #{values[:name]}"
  end

  # Closes a location. What was sold there keeps pointing at it.
  def close(db, merchant_id:, id:) = change(db, merchant_id, id, { archived_at: Sequel::CURRENT_TIMESTAMP })

  def add(db, merchant_id, values)
    Jwallet::Shared::Db.transaction(db) do
      raise InvalidRequest, "a shop can have at most #{MAX_LOCATIONS} locations" if list(db, merchant_id:).size >= MAX_LOCATIONS

      db[TABLE].returning.insert(id: SecureRandom.uuid, merchant_id:, **values).first
    end
  end

  def change(db, merchant_id, id, values)
    row = db[TABLE].where(id:, merchant_id:, archived_at: nil).returning.update(values).first if uuids?(id, merchant_id)
    row or raise NotFound, "location #{id} not found"
  end

  def text!(field, given, longest)
    text = given.to_s.gsub(HIDDEN, " ").squeeze(" ").strip
    raise InvalidRequest, "#{field} must be at most #{longest} characters" if text.length > longest

    text
  end

  def uuids?(*ids) = ids.all? { Jwallet::Shared::Ids.uuid?(it) }
  private_class_method :add, :change, :text!, :uuids?
end
