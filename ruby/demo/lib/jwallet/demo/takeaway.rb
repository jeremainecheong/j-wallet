# frozen_string_literal: true

require "securerandom"

module Jwallet
  module Demo
    # The online store of the shop with a till: customers order ahead, staff
    # make it and hand it over.
    class Takeaway
      # It opened after the till. The rate is online orders on an ordinary day.
      OPENS = 146
      RATE = 6.0
      ALL_DAY = ::Store::Calendar::DAYS.to_h { [it, [[0, 1440]]] }.freeze
      HOURS = ::Store::Calendar::DAYS.to_h { [it, [[7 * 60, 22 * 60]]] }.freeze
      ABOUT = "Good things for the home, the garden and the table. Order ahead and it is waiting by the window when you walk in."
      PICKUP_NOTE = "Skip the queue: your order is on the shelf by the window, with your number on it."
      # People without an account.
      PASSERS_BY = %w[Ama Bruno Cleo Dara Ewan Freya Gus Hana Ivo June Kofi Lena].freeze
      # Seconds from paid to started, made and collected.
      PACE = [60..260, 180..420, 120..600].freeze
      # Time zones with a name people know; the rest are called by their offset.
      ZONES = { 0 => "UTC", 28_800 => "Asia/Singapore", 32_400 => "Asia/Tokyo", 3600 => "Europe/Paris",
                -18_000 => "America/New_York", -28_800 => "America/Los_Angeles" }.freeze

      def self.zone(utc_offset)
        hours, rest = utc_offset.divmod(3600)
        ZONES.fetch(utc_offset) { rest.zero? ? "Etc/GMT#{'+' if hours.negative?}#{-hours}" : "UTC" }
      end

      def initialize(actions)
        @db = actions.db
        @actions = actions
        @shop = Catalog.shop(Catalog::TILL.shop)
      end

      # History is written in a few minutes, whatever the time, so until settle the doors
      # never close and nobody waits for a free time.
      def open(utc_offset)
        Merchants.set_time_zone!(@db, merchant_id:, time_zone: Takeaway.zone(utc_offset))
        photo_id = Shelf.photo(@db, merchant_id, "shop")
        location_id = ::Locations.list(@db, merchant_id:).first.fetch(:id) # where the first tills are
        ::Store.save(@db, merchant_id:, slug: @shop.slug, about: ABOUT, location_id:, pickup_note: PICKUP_NOTE,
                          hours: ALL_DAY, prep_minutes: 10, slot_minutes: 15, days_ahead: 2, published: true,
                          **{ photo_id: }.compact)
      end

      def settle = ::Store.save(@db, merchant_id:, hours: HOURS, slot_limit: 12)

      # Places an order for [[name, price], ...]. Later ones wait for one of the times on offer.
      def order(buyer, basket, later: false)
        lines = Shelf.lines(@db, merchant_id, basket)
        subtotal = basket.sum(&:last) + Catalog.counter_tax(basket)
        about = { customer: buyer.first_name, buyer_id: @actions.id_of(buyer) } unless buyer.guest?
        about ||= { customer: PASSERS_BY.sample }
        code = ::Store::Pickups.place(@db, actor: Actions::ACTOR, key: SecureRandom.uuid, slug:, lines:, subtotal:,
                                           follow_url: "#{ENV.fetch('WEB_BASE_URL', 'http://localhost:3000')}/o/",
                                           pickup_at: (a_time if later), **about)
        ::Store::Pickups.follow(@db, code:)
      end

      # Staff make it and hand it over, as far as they had got by `ends_at`.
      def make(id, ends_at:, rng:)
        %w[PREPARING READY COLLECTED].zip(PACE).each do |stage, wait|
          Timeline.pass(rng.rand(wait))
          break if Timeline.moment.to_i >= ends_at

          move(id, stage)
        end
      end

      def move(id, stage) = ::Store::Pickups.move(@db, merchant_id:, id:, stage:)
      def cancel(id) = ::Store::Pickups.cancel(@db, id:, by: "SHOP")
      def queue = ::Store::Pickups.queue(@db, merchant_id:)

      private

      def merchant_id = @actions.world.shop(@shop).fetch("merchant_id")
      def slug = ::Store.find(@db, merchant_id:)[:slug]

      def a_time
        store = ::Store.find(@db, merchant_id:)
        ::Store::Calendar.new(store, busy: ::Store::Pickups.busy(@db, store)).days.flat_map(&:slots).first(16).sample
      end
    end
  end
end
