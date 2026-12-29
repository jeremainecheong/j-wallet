# frozen_string_literal: true

# Support staff and one customer: finding a buyer or a shop, seeing where they
# stand, and stopping or allowing one product.
#
# Each call takes the operator's session token rather than an operator, so the
# rules here hold whatever the caller says: a live session, the right role, and
# an entry in the audit log for every search, every customer opened and every
# change. The log keeps who was shown and never what was typed, because names
# and addresses must not collect in a log that nothing can be removed from.
module Support
  KINDS = %w[buyer merchant].freeze
  # May change what a customer can do. The others only look.
  ACTING_ROLES = %w[OPERATOR ADMIN].freeze
  # See names and addresses in full.
  FULL_DETAIL_ROLES = ACTING_ROLES
  # What a customer may be told. Anything more specific goes in the note.
  REASONS = %w[account_review unusual_activity reported customer_request].freeze
  MAX_NOTE = 500

  class InvalidRequest < StandardError; end
  class NotFound < StandardError; end
  # The operator's role may not do this.
  class NotAllowed < StandardError; end

  # Which customer: kind is buyer or merchant.
  Ref = Data.define(:kind, :id) do
    def to_s = "#{kind}:#{id}"
  end

  # What we know about a customer. products: [Product]; balances:
  # [[bucket, Money]]; people: [Person].
  Customer = Data.define(:ref, :name, :email, :details_hidden, :may_act, :joined_at, :last_seen_at, :verification, :country,
                         :mode, :balances, :products, :people)
  Product = Data.define(:name, :allowed, :reasons, :stops)
  Stop = Data.define(:id, :reason, :note, :stopped_by, :stopped_at)
  Person = Data.define(:name, :email, :role)

  module_function

  # Returns [matches, more]: up to Search::LIMIT Search::Match, best first.
  def find(db, token:, text:, ip: nil)
    operator = Operators.authenticate(db, token:)
    matches, more = Search.new(db).call(text)
    record(db, operator, "customer.searched", nil, ip:,
           matched_on: matches.map(&:matched_on).uniq, shown: matches.map { it.ref.to_s })
    matches = matches.map { |match| match.with(name: person(match), email: Privacy.email(match.email)) } unless full?(operator)
    [matches, more]
  end

  def open(db, token:, kind:, id:, ip: nil)
    operator = Operators.authenticate(db, token:)
    customer = Standing.new(db).call(ref!(kind, id))
    record(db, operator, "customer.opened", customer.ref, ip:)
    present(customer, operator)
  end

  # Stops one product, once per key. Returns the customer as they now stand.
  def stop(db, token:, kind:, id:, key:, product:, reason:, note: "")
    operator, ref = acting!(db, token, kind, id)
    raise InvalidRequest, "reason must be one of #{REASONS.join(', ')}" unless REASONS.include?(reason)
    raise InvalidRequest, "key is required" if key.to_s.empty?

    note = note.to_s.strip
    raise InvalidRequest, "note must be at most #{MAX_NOTE} characters" if note.length > MAX_NOTE

    Standing.new(db).exists!(ref)
    pack(ref).restrict(db, actor: operator["operator_id"], key:, "#{ref.kind}_id": ref.id, product:, reason:, note:)
    present(Standing.new(db).call(ref), operator)
  end

  # Undoes one stop. The id must be one of this customer's, so a page left
  # open on someone else cannot change the wrong person.
  def allow(db, token:, kind:, id:, stop_id:)
    operator, ref = acting!(db, token, kind, id)
    owner = Jwallet::Shared::Ids.uuid?(stop_id) &&
            db[pack(ref)::RESTRICTIONS].where(id: stop_id).get(:"#{ref.kind}_id")
    raise NotFound, "stop #{stop_id} not found" unless owner == ref.id

    pack(ref).lift_restriction(db, actor: operator["operator_id"], restriction_id: stop_id)
    present(Standing.new(db).call(ref), operator)
  end

  def acting!(db, token, kind, id)
    operator = Operators.authenticate(db, token:)
    ref = ref!(kind, id)
    return [operator, ref] if ACTING_ROLES.include?(operator["role"])

    record(db, operator, "customer.change_refused", ref, role: operator["role"])
    raise NotAllowed, "your role can look but not stop or allow anything"
  end

  def ref!(kind, id)
    raise InvalidRequest, "kind must be buyer or merchant" unless KINDS.include?(kind)
    raise NotFound, "#{kind} #{id} not found" unless Jwallet::Shared::Ids.uuid?(id)

    Ref.new(kind:, id: id.downcase)
  end

  def pack(ref) = ref.kind == "buyer" ? Identity : Onboarding
  def full?(operator) = FULL_DETAIL_ROLES.include?(operator["role"])

  # A shop's name is on its storefront; a buyer's is not.
  def person(found) = found.ref.kind == "buyer" ? Privacy.name(found.name) : found.name

  def present(customer, operator)
    return customer.with(may_act: true) if full?(operator)

    people = customer.people.map { it.with(name: Privacy.name(it.name), email: Privacy.email(it.email)) }
    customer.with(name: person(customer), email: Privacy.email(customer.email), people:, details_hidden: true)
  end

  def record(db, operator, action, ref, **details)
    Audit.record(db, action:, actor_type: "operator", actor_id: operator["operator_id"], target: ref, ip: details[:ip],
                     details: { actor_name: operator["name"], **details.except(:ip) })
  end

  private_class_method :acting!, :ref!, :pack, :full?, :person, :present, :record
end
