# frozen_string_literal: true

require "json"

# The append-only log of security-relevant actions: who, what, to what, from
# where. Record inside the transaction of the change it describes, so neither
# exists without the other. Never put secrets, codes or card data in details.
module Audit
  EVENTS = Sequel[:audit][:events]
  ACTOR_TYPES = %w[operator buyer merchant service anonymous].freeze
  ACTION = /\A[a-z_]+(\.[a-z_]+)+\z/
  MAX_TEXT = 200

  module_function

  def record(db, action:, actor_type:, actor_id: nil, target: nil, ip: nil, details: {})
    raise ArgumentError, "unknown actor type #{actor_type}" unless ACTOR_TYPES.include?(actor_type)
    raise ArgumentError, "action must be dotted lower case" unless ACTION.match?(action)

    db[EVENTS].insert(action:, actor_type:, actor_id: text(actor_id), target: text(target), ip: text(ip),
                      details: Sequel.cast(JSON.generate(details), :jsonb))
    nil
  end

  def text(value) = value.to_s.empty? ? nil : value.to_s[0, MAX_TEXT]
  private_class_method :text
end
