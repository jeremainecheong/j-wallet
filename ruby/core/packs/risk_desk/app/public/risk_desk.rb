# frozen_string_literal: true

# What staff do about fraud. Every change takes the token of an operator's
# session, so nobody but core decides who may, and each one is in the audit log
# in the same transaction.
module RiskDesk
  # Looking is for every operator; deciding is not.
  DECIDERS = %w[OPERATOR ADMIN].freeze
  RULE_MAKERS = %w[ADMIN].freeze
  MAX_NOTE = 500

  class InvalidRequest < StandardError; end

  # code: session_ended, not_allowed, already_decided or no_such_review.
  class Refused < StandardError
    attr_reader :code

    def initialize(code, message)
      @code = code
      super(message)
    end
  end

  Decision = Data.define(:status, :refunds)

  module_function

  # Settles a review. approve: a kept-back payment is released to the shop, and
  # anything that was stopped may be asked for again for three days. Otherwise
  # a payment is refunded, and the same thing is refused for 30 days. remember
  # says what goes on the lists. Returns a Decision.
  def decide(db, token:, review_id:, approve:, note: "", remember: [], ip: nil)
    Decide.new(db, operator: operator!(db, token, DECIDERS), ip:).call(review_id:, approve:, note: note!(note), remember:)
  end

  # value: an id, or a customer's email address.
  def add_entry(db, token:, kind:, value:, trust:, note: "", ip: nil)
    operator = operator!(db, token, DECIDERS)
    value = find_value!(db, kind, value.to_s.strip)
    change(db, operator, "risk.entry_added", ip:) do |by|
      id = Risk::Entries.add(db, kind:, value:, treatment: trust ? "TRUST" : "BLOCK", by:, note: note!(note))
      [id, "#{kind}:#{value}", { trust: }]
    end
  end

  def remove_entry(db, token:, id:, ip: nil)
    operator = operator!(db, token, DECIDERS)
    raise InvalidRequest, "id must be a UUID" unless Jwallet::Shared::Ids.uuid?(id)

    change(db, operator, "risk.entry_removed", ip:) do |by|
      entry = Risk::Entries.remove(db, id, by:) or next
      [id, "#{entry[:kind]}:#{entry[:value]}", { treatment: entry[:treatment] }]
    end
  end

  def try_rule(db, token:, rule:)
    operator!(db, token, Operators::ROLES)
    invalid_as_request { Risk::StaffRules.try(db, **rule) }
  end

  def add_rule(db, token:, rule:, ip: nil)
    operator = operator!(db, token, RULE_MAKERS)
    invalid_as_request do
      change(db, operator, "risk.rule_added", ip:) { |by| [Risk::StaffRules.add(db, by:, **rule), "rule", rule] }
    end
  end

  def remove_rule(db, token:, id:, ip: nil)
    operator = operator!(db, token, RULE_MAKERS)
    raise InvalidRequest, "id must be a UUID" unless Jwallet::Shared::Ids.uuid?(id)

    change(db, operator, "risk.rule_removed", ip:) do |by|
      rule = Risk::StaffRules.remove(db, id, by:) or next
      [id, "rule:#{id}", { name: rule[:name] }]
    end
  end

  def operator!(db, token, roles)
    operator = Operators.authenticate(db, token:)
    return operator if roles.include?(operator.fetch("role"))

    raise Refused.new("not_allowed", "Your role can look at this but not change it.")
  rescue Operators::Unauthenticated
    raise Refused.new("session_ended", "Sign in to continue.")
  end

  def find_value!(db, kind, value)
    raise InvalidRequest, "choose a customer or a shop" unless %w[buyer merchant].include?(kind)
    return BuyerAccounts.find_by_email!(db, value).fetch("buyer_id") if kind == "buyer" && value.include?("@")
    raise InvalidRequest, "that is not an id or an email address" unless Jwallet::Shared::Ids.uuid?(value)

    kind == "buyer" ? BuyerAccounts.find!(db, value).fetch("buyer_id") : Merchants.find!(db, value)[:id]
  rescue BuyerAccounts::NotFound, Merchants::NotFound
    raise InvalidRequest, "nobody here has that id or address"
  end

  # Runs one change and writes it down. The block gives [result, target,
  # details], or nil when there was nothing to change.
  def change(db, operator, action, ip:)
    Jwallet::Shared::Db.transaction(db) do
      result, target, details = yield operator.fetch("name")
      next unless target

      Audit.record(db, action:, actor_type: "operator", actor_id: operator.fetch("operator_id"), target:, ip:,
                       details: { actor_name: operator.fetch("name"), **details })
      result
    end
  end

  def note!(note)
    note = note.to_s.strip
    raise InvalidRequest, "keep the note under #{MAX_NOTE} characters" if note.length > MAX_NOTE

    note
  end

  def invalid_as_request
    yield
  rescue Risk::StaffRules::Invalid => e
    raise InvalidRequest, e.message
  end
  private_class_method :operator!, :find_value!, :change, :note!, :invalid_as_request
end
