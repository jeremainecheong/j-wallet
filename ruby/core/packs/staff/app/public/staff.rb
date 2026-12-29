# frozen_string_literal: true

require "digest"
require "securerandom"

# The people who stand at a shop's tills, and their PINs.
module Staff
  TABLE = Sequel[:onboarding][:staff]
  PLACES = Sequel[:onboarding][:staff_locations]
  SIGN_INS = Sequel[:onboarding][:staff_sign_ins]
  MAX_STAFF = 500
  MAX_NAME = 60
  # Control characters can reorder or hide text.
  HIDDEN = /[\p{Cc}\p{Bidi_Control}]/
  SIGN_IN_TTL = 16 * 3600 # longer than any shift, shorter than a day
  TRIES = 5
  WAIT = 5 * 60
  MOST_MISSES = 20

  class NotFound < StandardError; end
  class InvalidRequest < StandardError; end

  # Refused at the till. code says why.
  class Refused < StandardError
    attr_reader :code

    def initialize(message, code:)
      super(message)
      @code = code
    end
  end

  module_function

  # within, here and below: the locations whoever asks is kept to, nil for none
  # in particular. They change only people who work nowhere else.

  # The shop's people by name, each with :location_ids. With a location, only
  # those who work there.
  def list(db, merchant_id:, location_id: nil, within: nil)
    people = db[TABLE].where(merchant_id: Merchants.find!(db, merchant_id)[:id], archived_at: nil).order(:name, :id).all
    people = with_places(db, people)
    people = people.select { works_at?(it, location_id) } if location_id
    within ? people.select { |person| within.any? { works_at?(person, it) } } : people
  end

  # Does this shop keep track of who is at the till?
  def used?(db, merchant_id:) = !db[TABLE].where(merchant_id:, archived_at: nil).empty?

  # One of the shop's own people. Another shop's is reported as missing.
  def find!(db, merchant_id:, id:)
    row = db[TABLE].where(id:, merchant_id:, archived_at: nil).first if uuids?(id, merchant_id)
    row or raise NotFound, "this person is not on your staff"
    with_places(db, [row]).first
  end

  # Holds the person until commit, so two changes to their shifts cannot cross.
  def lock!(db, merchant_id, id)
    find!(db, merchant_id:, id:)
    db[TABLE].where(id:).for_update.get(:id)
  end

  # Id => name, people who left included.
  def names(db, ids) = ids.empty? ? {} : db[TABLE].where(id: ids).select_hash(:id, :name)

  # Adds someone, or changes the person with this id. Without a pin the old
  # one stays. location_ids: where they work, empty for everywhere.
  def save(db, merchant_id:, name:, pin: nil, location_ids: [], id: nil, within: nil)
    values = { name: name!(name) }
    values.update(Pin.columns(pin)) unless id && pin.to_s.empty?
    # id keeps its value in here: the database may ask for all of this again, and nobody new was added then.
    saved = Jwallet::Shared::Db.transaction(db) do
      only_theirs!(db, merchant_id, id, location_ids, within) if within
      location_ids.uniq.each { Locations.find!(db, merchant_id:, id: it) }
      staff_id = id ? change(db, merchant_id, id, values) : add(db, merchant_id, values)
      db[PLACES].where(staff_id:).delete
      db[PLACES].multi_insert(location_ids.uniq.map { { staff_id:, location_id: it } })
      staff_id
    end
    find!(db, merchant_id:, id: saved)
  end

  # They leave, and their shift ends. Their past sales keep their name.
  def remove(db, merchant_id:, id:, within: nil)
    person = find!(db, merchant_id:, id:)
    only_theirs!(db, merchant_id, id, person[:location_ids], within) if within
    Shifts.clock_out(db, staff_id: id)
    Jwallet::Shared::Db.transaction(db) do
      db[TABLE].where(id:).update(archived_at: Sequel::CURRENT_TIMESTAMP)
      sign_out_everywhere(db, id)
    end
    person
  end

  # Checks a PIN. Returns [person, token]; the token is not stored.
  def sign_in(db, merchant_id:, id:, pin:, location_id: nil)
    person = at_work!(find!(db, merchant_id:, id:), location_id)
    outcome, token = Jwallet::Shared::Db.transaction(db) { check(db, id, pin) }
    refuse_pin!(outcome) unless token
    [person, token]
  end

  def sign_out(db, token:)
    db[SIGN_INS].where(token_hash: digest(token)).delete
    nil
  end

  # Who holds this token, or nil. Someone who may not work at the location is nobody there.
  def at_till(db, merchant_id:, token:, location_id: nil)
    return if token.to_s.empty?

    person = holder(db, digest(token), merchant_id)
    person if person && works_at?(person, location_id)
  end

  # In one question, because every sale asks this: a row for each place the person is kept to.
  def holder(db, token_hash, merchant_id)
    rows = db[TABLE.as(:p)].join(SIGN_INS.as(:s), staff_id: Sequel[:p][:id])
                           .left_join(PLACES.as(:w), staff_id: Sequel[:p][:id])
                           .where(Sequel[:s][:token_hash] => token_hash, Sequel[:p][:merchant_id] => merchant_id,
                                  Sequel[:p][:archived_at] => nil)
                           .where { s[:expires_at] > Sequel.function(:now) }
                           .select_all(:p).select_append(Sequel[:w][:location_id]).order(Sequel[:w][:location_id]).all
    rows.first&.except(:location_id)&.merge(location_ids: rows.filter_map { it[:location_id] })
  end

  # Refuses unless the person works at some of these places and at no others, now and after the change.
  def only_theirs!(db, merchant_id, id, location_ids, within)
    if location_ids.empty? || (location_ids - within).any?
      raise Refused.new("Choose which of your locations they work at.", code: "staff_elsewhere")
    end
    return unless id

    person = find!(db, merchant_id:, id:)
    return if person[:location_ids].any? && (person[:location_ids] - within).empty?

    raise Refused.new("#{person[:name]} works at other locations too. Ask an owner or admin.", code: "staff_elsewhere")
  end

  def works_at?(person, location_id)
    location_id.nil? || person[:location_ids].empty? || person[:location_ids].include?(location_id)
  end

  def with_places(db, people)
    places = db[PLACES].where(staff_id: people.map { it[:id] }).order(:location_id).select_hash_groups(:staff_id, :location_id)
    people.map { it.merge(location_ids: places.fetch(it[:id], [])) }
  end

  def add(db, merchant_id, values)
    raise InvalidRequest, "a shop can have at most #{MAX_STAFF} staff" if list(db, merchant_id:).size >= MAX_STAFF

    db[TABLE].returning(:id).insert(id: SecureRandom.uuid, merchant_id:, **values).first[:id]
  end

  def change(db, merchant_id, id, values)
    find!(db, merchant_id:, id:)
    db[TABLE].where(id:).update(values)
    sign_out_everywhere(db, id) if values.key?(:pin_hash)
    id
  end

  # [:right, token], or why not: :wait, :locked or the tries left.
  def check(db, id, pin)
    row = db[TABLE].where(id:).select_append(Sequel.lit("pin_wait > now()").as(:waiting)).for_update.first
    return [:locked] if row[:pin_misses] >= MOST_MISSES
    return [:wait] if row[:waiting]
    return [missed(db, row)] unless Pin.right?(row, pin)

    db[TABLE].where(id:).update(pin_misses: 0, pin_wait: nil)
    db[SIGN_INS].where(staff_id: id).where { expires_at <= Sequel.function(:now) }.delete
    [:right, new_token(db, id)]
  end

  def new_token(db, id)
    token = "stf_#{SecureRandom.alphanumeric(43)}" # ~256 bits
    db[SIGN_INS].insert(token_hash: digest(token), staff_id: id,
                        expires_at: Sequel.lit("now() + ?::INTERVAL", "#{SIGN_IN_TTL} seconds"))
    token
  end

  def missed(db, row)
    misses = row[:pin_misses] + 1
    left = TRIES - (misses % TRIES)
    wait = Sequel.lit("now() + ?::INTERVAL", "#{WAIT} seconds") if left == TRIES
    db[TABLE].where(id: row[:id]).update(pin_misses: misses, pin_wait: wait)
    return :locked if misses >= MOST_MISSES

    wait ? :wait : left
  end

  def refuse_pin!(outcome)
    case outcome
    when :locked then raise Refused.new("Too many wrong PINs. A manager can set a new one.", code: "staff_pin_locked")
    when :wait then raise Refused.new("Too many wrong PINs. Try again in five minutes.", code: "staff_pin_wait")
    else raise Refused.new("That PIN is not right. #{outcome} #{outcome == 1 ? 'try' : 'tries'} left.", code: "staff_pin_wrong")
    end
  end

  def at_work!(person, location_id)
    return person if works_at?(person, location_id)

    raise Refused.new("#{person[:name]} does not work at this location.", code: "staff_elsewhere")
  end

  def name!(given)
    name = given.to_s.gsub(HIDDEN, " ").squeeze(" ").strip
    return name if name.length.between?(1, MAX_NAME)

    raise InvalidRequest, name.empty? ? "name is required" : "name must be at most #{MAX_NAME} characters"
  end

  def sign_out_everywhere(db, id) = db[SIGN_INS].where(staff_id: id).delete
  def digest(token) = Sequel.blob(Digest::SHA256.digest(token.to_s))
  def uuids?(*ids) = ids.all? { Jwallet::Shared::Ids.uuid?(it) }
  private_class_method :holder, :with_places, :only_theirs!, :add, :change, :check, :missed, :refuse_pin!, :at_work!, :name!,
                       :sign_out_everywhere, :digest, :new_token, :uuids?
end
