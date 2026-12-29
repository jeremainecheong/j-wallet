# frozen_string_literal: true

require "securerandom"

module Catalog
  # Pictures of products, made small by the browser before they are sent.
  module Photos
    TABLE = Sequel[:orders][:product_photos]
    # Everything that shows a photo.
    USERS = [PRODUCTS, Sequel[:orders][:stores]].freeze
    MAX_BYTES = 400_000
    # What the first bytes of each kind look like. The sender's word for it is not taken.
    KINDS = { "image/webp" => /\ARIFF....WEBP/mn, "image/jpeg" => /\A\xFF\xD8\xFF/n,
              "image/png" => /\A\x89PNG\r\n\x1A\n/n }.freeze

    module_function

    # Returns the new photo's id. It belongs to no product until one is saved with it.
    def add(db, merchant_id:, bytes:)
      bytes = bytes.b
      type, = KINDS.find { |_, start| bytes.match?(start) }
      raise InvalidRequest, "the photo must be a WebP, JPEG or PNG picture" unless type
      raise InvalidRequest, "the photo must be at most #{MAX_BYTES / 1000} kB" if bytes.bytesize > MAX_BYTES

      Merchants.find!(db, merchant_id)
      forget_unused(db, merchant_id)
      id = SecureRandom.uuid
      db[TABLE].insert(id:, merchant_id:, type:, bytes: Sequel.blob(bytes))
      id
    end

    # {type:, bytes:}
    def find!(db, id)
      photo = db[TABLE].where(id:).select(:type, :bytes).first if Jwallet::Shared::Ids.uuid?(id)
      photo or raise NotFound, "photo #{id} not found"
    end

    def owned?(db, merchant_id:, id:)
      Jwallet::Shared::Ids.uuid?(id) && !db[TABLE].where(id:, merchant_id:).empty?
    end

    # Replaced ones, and those uploaded for a product that was then not saved.
    def forget_unused(db, merchant_id)
      used = USERS.map { db[it].where(merchant_id:).exclude(photo_id: nil).select(:photo_id) }.reduce(:union)
      db[TABLE].where(merchant_id:).where { created_at < Sequel.lit("now() - INTERVAL '1 day'") }.exclude(id: used).delete
    end
    private_class_method :forget_unused
  end
end
