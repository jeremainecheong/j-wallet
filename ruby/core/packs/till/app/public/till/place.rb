# frozen_string_literal: true

module Till
  # Who is at which till. A device says which till it is (register_id) and
  # holds the token its user got for their PIN (staff_token). within: the
  # locations of the team member who is signed in on it, nil for everywhere.
  module Place
    module_function

    # What a till screen shows before selling: every till of the shop, which
    # one this is (nil when it has to be chosen), who can stand at it, and who does.
    def look(db, merchant_id:, register_id: nil, staff_token: nil, within: nil)
      registers = registers!(db, merchant_id, within)
      register = Registers.pick(registers, register_id)
      place = { registers:, register:, staff: [], person: nil, **Staff::Shifts.settings(db, merchant_id:) }
      return place if registers.any? && register.nil?

      location_id = register&.fetch(:location_id)
      working = place[:clock] ? Staff::Shifts.working(db, merchant_id:) : {}
      person = Staff.at_till(db, merchant_id:, token: staff_token, location_id:)
      place.merge(staff: Staff.list(db, merchant_id:, location_id:).map { it.merge(working_since: working[it[:id]]) },
                  person: person&.merge(working_since: working[person[:id]]))
    end

    # Someone types their PIN at a till. Returns [person, token].
    def sign_in(db, merchant_id:, id:, pin:, register_id: nil, within: nil)
      register = register!(db, merchant_id, register_id, within)
      Staff.sign_in(db, merchant_id:, id:, pin:, location_id: register&.fetch(:location_id))
    end

    # [register, person] for something done at the till. Either is nil when the
    # shop does not use them; refused when it does and they are missing.
    def staffed!(db, merchant_id:, register_id: nil, staff_token: nil, within: nil)
      register = register!(db, merchant_id, register_id, within)
      person = Staff.at_till(db, merchant_id:, token: staff_token, location_id: register&.fetch(:location_id))
      return [register, person] if person || !Staff.used?(db, merchant_id:)

      raise SaleClosed.new("Type your PIN to go on.", code: "till_staff_needed")
    end

    # The person at the till starts or ends work. Returns the shift, or nil when there was none to end.
    def clock(db, merchant_id:, working:, **at)
      register, person = staffed!(db, merchant_id:, **at)
      raise SaleClosed.new("Type your PIN to go on.", code: "till_staff_needed") unless person
      return Staff::Shifts.clock_out(db, staff_id: person[:id]) unless working

      Staff::Shifts.clock_in(db, merchant_id:, staff_id: person[:id], location_id: register&.fetch(:location_id))
    end

    # Somebody kept to some locations sells at a till there or not at all.
    def registers!(db, merchant_id, within)
      registers = Registers.list(db, merchant_id:, within:)
      return registers if within.nil? || registers.any?

      raise SaleClosed.new("There is no till at your location yet. Ask an owner or admin to add one.", code: "till_not_here")
    end

    def register!(db, merchant_id, id, within)
      registers = registers!(db, merchant_id, within)
      register = Registers.pick(registers, id)
      return register if register || registers.empty?

      raise SaleClosed.new("Choose which till this is.", code: "till_not_chosen")
    end
    private_class_method :registers!, :register!
  end
end
