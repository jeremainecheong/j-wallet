# frozen_string_literal: true

module Jwallet
  module Demo
    # The people at a shop's tills: hired for a place, clocked in and out, and selling under their own PIN.
    class Crew
      PIN = "1234"
      LONG_ENOUGH = 7 * 3600

      def initialize(actions, till = Catalog::TILL)
        @actions = actions
        @db = actions.db
        @shop = Catalog.shop(till.shop)
        @places = till.places
        @tokens = {}
        @strangers = []
        @lock = Mutex.new
      end

      # Opens a place with its tills and people. A manager runs that place and sees no other.
      def open(place)
        ::Staff::Shifts.set_settings(@db, merchant_id:, clock: true, share_tips: true)
        location_id = Locations.save(@db, merchant_id:, name: place.name, address: place.address)[:id]
        place.tills.each do |name|
          ::Till::Registers.save(@db, merchant_id:, name:, location_id:)
          Timeline.pass(30)
        end
        place.staff.each { |name| ::Staff.save(@db, merchant_id:, name:, pin: PIN, location_ids: [location_id]) }
        ShopFront.new(@actions).add_manager(@shop, place.manager, [location_id]) if place.manager
      end

      def clock_in(shift)
        location_id = register(shift.stand)[:location_id]
        ::Staff::Shifts.clock_in(@db, merchant_id:, staff_id: id_of(shift.seller), location_id:)
      end

      def clock_out(shift) = ::Staff::Shifts.clock_out(@db, staff_id: id_of(shift.seller))

      # The end of the day at a till. A day without sales has nothing to close.
      def close(shift)
        stand = shift.stand
        ::Till::Closings.create(@db, id: SecureRandom.uuid, merchant_id:, closed_by: team_member(stand), at: at(stand))
      rescue ::Till::SaleClosed => e
        raise unless e.code == "till_empty"
      end

      # How core is told where a sale is made and by whom.
      def at(stand) = { register_id: register(stand)[:id], staff_token: token(stand.seller) }

      # Whose account the till is signed in with.
      def team_member(stand)
        place = @places.find { it.name == stand.place } || @places.first
        @db[Accounts::USERS].where(email: "#{place.device}@#{@shop.domain}").get(:id)
      end

      # Someone at work right now, or nil. Visitors may have changed anything, so this asks the database.
      def someone(rng)
        register = ::Till::Registers.list(@db, merchant_id:).sample(random: rng) or return
        working = ::Staff::Shifts.working(@db, merchant_id:)
        people = ::Staff.list(@db, merchant_id:, location_id: register[:location_id]).reject { @strangers.include?(it[:name]) }
        person = people.select { working.key?(it[:id]) }.sample(random: rng) || people.first or return
        Rota::Stand.new(place: register[:location_name], till: register[:name], seller: person[:name])
      end

      # Nobody works around the clock: after a long day a colleague takes over.
      def change_over(now = Time.now)
        shifts = ::Staff::Shifts.list(@db, merchant_id:, from: now - 86_400, to: now)
        shifts.select { it[:ended_at].nil? && it[:started_at] < now - LONG_ENOUGH }.each do |shift|
          location_id = shift[:location_id]
          working = ::Staff::Shifts.working(@db, merchant_id:)
          rested = ::Staff.list(@db, merchant_id:, location_id:).reject { working.key?(it[:id]) }.sample or next
          ::Staff::Shifts.clock_out(@db, staff_id: shift[:staff_id])
          ::Staff::Shifts.clock_in(@db, merchant_id:, staff_id: rested[:id], location_id:)
        end
      end

      # Where strangers share the tills, one of them typing wrong PINs must not lock out the rest.
      def forgive = @db[::Staff::TABLE].where(merchant_id:).exclude(pin_misses: 0).update(pin_misses: 0, pin_wait: nil)

      private

      def merchant_id = @actions.world.shop(@shop).fetch("merchant_id")
      def id_of(name) = ::Staff.list(@db, merchant_id:).find { it[:name] == name }.fetch(:id)

      def register(stand)
        ::Till::Registers.list(@db, merchant_id:).find { it[:location_name] == stand.place && it[:name] == stand.till }
      end

      # What they got for their PIN, for as long as it lasts. Someone whose PIN a visitor changed is left alone from then on.
      def token(name)
        @lock.synchronize do
          held = @tokens[name]
          next held if held && ::Staff.at_till(@db, merchant_id:, token: held)

          @tokens[name] = ::Staff.sign_in(@db, merchant_id:, id: id_of(name), pin: PIN).last
        end
      rescue ::Staff::Refused
        @strangers << name
        raise
      end
    end
  end
end
