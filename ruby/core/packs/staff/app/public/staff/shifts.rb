# frozen_string_literal: true

require "securerandom"

module Staff
  # When people worked. They clock in and out at the till; someone who may
  # manage them can correct the times. A break is clocking out and in again.
  module Shifts
    TABLE = Sequel[:onboarding][:staff_shifts]
    SETTINGS = Sequel[:onboarding][:staff_settings]
    LONGEST = 24 * 3600
    MOST_DAYS = 35 # what one report or list may cover

    module_function

    # {clock:, share_tips:}. Tips can only be shared by people who clock in.
    def settings(db, merchant_id:)
      db[SETTINGS].where(merchant_id:).select(:clock, :share_tips).first || { clock: false, share_tips: false }
    end

    def set_settings(db, merchant_id:, clock:, share_tips:)
      raise InvalidRequest, "tips can only be shared when staff clock in" if share_tips && !clock

      Merchants.find!(db, merchant_id)
      db[SETTINGS].insert_conflict(target: :merchant_id, update: { clock:, share_tips: })
                  .insert(merchant_id:, clock:, share_tips:)
      settings(db, merchant_id:)
    end

    # Staff id => since when, for those working now.
    def working(db, merchant_id:) = db[TABLE].where(merchant_id:, ended_at: nil).select_hash(:staff_id, :started_at)

    # Starts a shift. Someone working elsewhere is moved here; here already, nothing changes. Returns the open shift.
    def clock_in(db, merchant_id:, staff_id:, location_id: nil)
      clocks = settings(db, merchant_id:)[:clock]
      raise Refused.new("This shop does not track working hours.", code: "staff_clock_off") unless clocks

      Jwallet::Shared::Db.transaction(db) do
        now = db.get(Sequel.function(:now))
        open = lock!(db, staff_id)
        next open if open && open[:location_id] == location_id

        end_at(db, open, now) if open
        db[TABLE].returning.insert(id: SecureRandom.uuid, merchant_id:, staff_id:, location_id:, started_at: now).first
      end
    end

    # Ends the shift, if there is one. Returns it.
    def clock_out(db, staff_id:)
      Jwallet::Shared::Db.transaction(db) do
        open = lock!(db, staff_id)
        open && end_at(db, open, db.get(Sequel.function(:now)))
      end
    end

    # Shifts that touch the time from..to, latest first, each with :name.
    def list(db, merchant_id:, from:, to:, location_id: nil, within: nil)
      check_range!(from, to)
      scope = db[TABLE.as(:w)].join(Staff::TABLE.as(:p), id: Sequel[:w][:staff_id])
                              .where(where_worked(merchant_id, location_id, within))
                              .where { (w[:started_at] < to) & ((w[:ended_at] =~ nil) | (w[:ended_at] > from)) }
      scope.reverse(Sequel[:w][:started_at], Sequel[:w][:id]).select(Sequel[:w].*, Sequel[:p][:name]).all
    end

    # Adds a shift, or corrects the one with this id. ended_at nil: still
    # working. within: the locations whoever changes it is kept to.
    def save(db, merchant_id:, staff_id:, started_at:, ended_at:, changed_by:, location_id: nil, id: nil, within: nil)
      check_times!(started_at, ended_at)
      was = id && find!(db, merchant_id, id, within)
      check_theirs!(db, merchant_id, staff_id, location_id, within) if within
      check_place!(db, merchant_id, location_id) unless was && was[:location_id] == location_id # it may have closed since
      values = { staff_id:, location_id:, started_at:, ended_at:, changed_by: }
      Jwallet::Shared::Db.transaction(db) do
        Staff.lock!(db, merchant_id, staff_id)
        check_overlap!(db, id, values)
        next db[TABLE].where(id:).returning.update(values).first if id

        db[TABLE].returning.insert(id: SecureRandom.uuid, merchant_id:, **values).first
      end
    end

    def delete(db, merchant_id:, id:, within: nil)
      find!(db, merchant_id, id, within).tap { db[TABLE].where(id:).delete }
    end

    # Seconds of the shift that fall between from and to.
    def seconds(shift, from, to, now = Time.now)
      [[shift[:ended_at] || now, to].min - [shift[:started_at], from].max, 0].max.to_i
    end

    def check_place!(db, merchant_id, location_id)
      return Locations.find!(db, merchant_id:, id: location_id) if location_id

      raise InvalidRequest, "choose where they worked" if Locations.list(db, merchant_id:).any?
    end

    def check_theirs!(db, merchant_id, staff_id, location_id, within)
      raise InvalidRequest, "choose one of your locations" unless within.include?(location_id)
      return if Staff.list(db, merchant_id:, within:).any? { it[:id] == staff_id }

      raise NotFound, "this person is not on your staff"
    end

    def where_worked(merchant_id, *places)
      [[Sequel[:w][:merchant_id], merchant_id], *places.compact.map { [Sequel[:w][:location_id], it] }]
    end

    def check_range!(from, to)
      raise InvalidRequest, "at most #{MOST_DAYS} days at a time" unless (to - from).between?(1, MOST_DAYS * 86_400)
    end

    def check_times!(from, to)
      raise InvalidRequest, "a shift cannot start later than now" if from > Time.now
      return if to.nil?

      raise InvalidRequest, "a shift cannot end later than now" if to > Time.now
      raise InvalidRequest, "a shift must end after it starts, within 24 hours" unless (to - from).between?(1, LONGEST)
    end

    def check_overlap!(db, id, values)
      others = db[TABLE].where(staff_id: values[:staff_id])
      others = others.exclude(id:) if id
      others = others.where { started_at < values[:ended_at] } if values[:ended_at]
      clash = others.where { (ended_at =~ nil) | (ended_at > values[:started_at]) }
      raise InvalidRequest, "they already have a shift at that time" unless clash.empty?
    end

    # Holds the person, so clocking in twice at once makes one shift.
    def lock!(db, staff_id)
      db[Staff::TABLE].where(id: staff_id).for_update.get(:id)
      db[TABLE].where(staff_id:, ended_at: nil).first
    end

    # A shift of no time at all is taken away.
    def end_at(db, shift, now)
      row = db[TABLE].where(id: shift[:id])
      return row.delete && shift.merge(ended_at: now) if shift[:started_at] >= now

      row.returning.update(ended_at: now).first
    end

    def find!(db, merchant_id, id, within)
      row = db[TABLE].where(id:, merchant_id:).first if [id, merchant_id].all? { Jwallet::Shared::Ids.uuid?(it) }
      raise NotFound, "shift not found" if row.nil? || (within && !within.include?(row[:location_id]))

      row
    end
    private_class_method :where_worked, :check_place!, :check_theirs!, :check_times!, :check_overlap!, :lock!, :end_at, :find!
  end
end
