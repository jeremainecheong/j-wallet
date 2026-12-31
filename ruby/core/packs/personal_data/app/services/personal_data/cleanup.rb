# frozen_string_literal: true

require "yaml"

module PersonalData
  # Removes what is older than config/retention.yml allows. Each rule runs
  # about once a day: it looks for old rows in a copy of the table from a few
  # seconds ago, which holds up nobody's payment, and removes them in small
  # transactions.
  class Cleanup
    FILE = File.expand_path("../../../config/retention.yml", __dir__)
    EVERY = "20 hours"
    BATCH = 500
    # The most rows one rule removes in one run; the rest go in the next.
    LIMIT = 200_000
    # In place of the name on an order somebody picked up.
    NOBODY = "Customer"
    # What was written on a gift card. The money on it stays.
    NO_WORDS = { from_name: "", to_name: "", message: "", to_email: nil }.freeze

    # Rows of table that match old, found by key. keep is filled in from the rule.
    # With empty, those columns get these values and the row stays.
    Target = Data.define(:table, :key, :old, :empty) do
      def initialize(table:, old:, key: "id", empty: nil) = super
    end

    TARGETS = {
      "sign_in_codes" => %w[identity.sign_in_codes accounts.sign_in_codes].map { Target.new(table: it, old: "created_at < %s") },
      "passkey_challenges" => [Target.new(table: "identity.passkey_challenges", old: "expires_at < %s")],
      "request_receipts" => [Target.new(table: "integration.idempotency_requests", key: "actor, operation, idem_key",
                                        old: "created_at < %s AND expires_at < now()")],
      "reward_addresses" => [Target.new(table: "rewards.visits", key: "payment_id",
                                        old: "created_at < %s AND claim_email IS NOT NULL",
                                        empty: { claim_until: nil, claim_email: nil })],
      "emails" => [Target.new(table: "integration.emails", old: "created_at < %s AND status != 'PENDING'"),
                   Target.new(table: "integration.demo_inbox", old: "sent_at < %s")],
      "ended_sessions" => [Target.new(table: "accounts.sessions", old: "COALESCE(revoked_at, expires_at) < %s"),
                           Target.new(table: "ops.operator_sessions", key: "token_hash",
                                      old: "COALESCE(revoked_at, expires_at) < %s")],
      "old_invites" => [Target.new(table: "accounts.invites", old: "COALESCE(accepted_at, revoked_at, expires_at) < %s")],
      # Attempts first: they point at their delivery.
      "shop_notifications" => [Target.new(table: "integration.merchant_webhook_attempts", old: "started_at < %s"),
                               Target.new(table: "integration.merchant_webhook_deliveries", key: "event_id, endpoint_id",
                                          old: "created_at < %s AND status != 'PENDING' AND NOT EXISTS (SELECT 1 FROM " \
                                               "integration.merchant_webhook_attempts AS a WHERE a.event_id = t.event_id " \
                                               "AND a.endpoint_id = t.endpoint_id)")],
      "card_network_messages" => [Target.new(table: "integration.stripe_events", key: "stripe_event_id",
                                             old: "received_at < %s AND applied_at IS NOT NULL")],
      "receipt_addresses" => %w[payments.payment_attempts payments.payments].map do |table|
        Target.new(table:, old: "created_at < %s AND receipt_email IS NOT NULL", empty: { receipt_email: nil })
      end,
      "pickup_names" => [Target.new(table: "orders.store_orders", old: "created_at < %s AND customer != '#{NOBODY}'",
                                    empty: { customer: NOBODY, email: nil, note: "" })],
      "gift_card_words" => [Target.new(table: "gifts.cards", key: "credit_id", empty: NO_WORDS,
                                       old: "created_at < %s AND (from_name != '' OR to_name != '' OR message != '' " \
                                            "OR to_email IS NOT NULL)")],
      "browsers" => [Target.new(table: "risk.devices", key: "buyer_id, device_key", old: "last_seen_at < %s")],
      # What waits for our staff stays until they decided.
      "fraud_checks" => [Target.new(table: "risk.assessments", old: "created_at < %s"),
                         Target.new(table: "risk.reviews", old: "created_at < %s AND status NOT IN ('WAITING', 'OPEN')"),
                         Target.new(table: "risk.findings", key: "pattern, kind, value", old: "seen_at < %s"),
                         Target.new(table: "risk.entries", old: "removed_at < %s")],
      "help_conversations" => [Target.new(table: "help_desk.requests", old: "state = 'CLOSED' AND state_since < %s")],
      # The time was fixed when the account was deleted.
      "kept_identities" => [Target.new(table: "personal_data.kept_identities", key: "buyer_id", old: "erase_after < now()")]
    }.freeze

    class << self
      def rules = @rules ||= YAML.safe_load_file(FILE).fetch("rules").each(&:freeze).freeze
      def keep(key) = rules.find { it["key"] == key }.fetch("keep")
    end

    # as_of: how old the copy that is searched is.
    def initialize(db, as_of: "-10s", limit: LIMIT)
      @db = db
      @as_of = as_of
      @limit = limit
    end

    # {"emails" => rows removed} for the rules that ran.
    def call
      recent = @db[CLEANUPS].where(more: false).where { ran_at > Sequel.lit("now() - INTERVAL '#{EVERY}'") }.select_map(:rule)
      self.class.rules.map { it["key"] }.reject { recent.include?(it) }.to_h { |key| [key, run(key)] }
    end

    private

    def run(key)
      removed = TARGETS.fetch(key).map { remove(it, self.class.keep(key)) }
      note(key, removed.sum, removed.any? { it >= @limit })
      removed.sum
    end

    def remove(target, keep)
      old = format(target.old, "now() - INTERVAL '#{keep}'")
      rows = @db.fetch("SELECT #{target.key} FROM #{target.table} AS t AS OF SYSTEM TIME '#{@as_of}' " \
                       "WHERE #{old} LIMIT #{@limit}").map(&:values)
      # The rule is checked again: a closed conversation may have been reopened.
      rows.each_slice(BATCH).sum { |keys| write(target, Sequel.lit(old), keys) }
    end

    def write(target, old, keys)
      columns = target.key.split(", ").map(&:to_sym)
      schema, table = target.table.split(".").map(&:to_sym)
      scope = @db[Sequel[schema][table].as(:t)].where(old).where(columns => keys)
      target.empty ? scope.update(target.empty) : scope.delete
    end

    def note(rule, removed, more)
      ran_at = Sequel::CURRENT_TIMESTAMP
      total = Sequel[:cleanups][:removed_total] + removed
      @db[CLEANUPS].insert_conflict(target: :rule, update: { ran_at:, removed:, more:, removed_total: total })
                   .insert(rule:, removed:, more:, removed_total: removed)
    end
  end
end
