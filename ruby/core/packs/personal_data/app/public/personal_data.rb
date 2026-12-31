# frozen_string_literal: true

require "json"
require "zlib"

# A buyer's own data: a copy of it, and its deletion.
#
# Both need a code from the buyer's inbox, because a phone left unlocked
# should not be enough to take everything or to end the account. Deletion
# waits two weeks, in which the buyer can take it back, and then as long as
# money or a question about money is still open. It removes the person and
# keeps the payments, whose records the law and the ledger both need.
module PersonalData
  DELETIONS = Sequel[:personal_data][:deletions]
  KEPT = Sequel[:personal_data][:kept_identities]
  CLEANUPS = Sequel[:personal_data][:cleanups]

  ACTIONS = %w[download delete].freeze
  GRACE = "14 days"
  MAX_REASON = 300

  class InvalidRequest < StandardError; end
  class NotFound < StandardError; end
  class NotAllowed < StandardError; end

  # Something about money must be settled first. blockers: see Blockers.
  class NotYet < StandardError
    attr_reader :blockers

    def initialize(blockers)
      super("the account cannot be deleted yet: #{blockers.join(', ')}")
      @blockers = blockers
    end
  end

  # delete_at: when the account will be deleted, or nil. blockers: what stands
  # in the way now.
  Standing = Data.define(:delete_at, :blockers)
  Rule = Data.define(:key, :what, :keep, :ran_at, :removed, :removed_total)
  Overview = Data.define(:rules, :scheduled, :held, :deleted, :may_look_up)

  module_function

  def standing(db, buyer_id:)
    BuyerAccounts.find!(db, buyer_id)
    Standing.new(delete_at: db[DELETIONS].where(buyer_id:, status: "SCHEDULED").get(:due_at), blockers: Blockers.of(db, buyer_id))
  end

  # Mails the code that the action needs. Returns what BuyerAccounts.start_sign_in does.
  def start_confirmation(db, buyer_id:, action:)
    raise InvalidRequest, "action must be download or delete" unless ACTIONS.include?(action)

    if action == "delete"
      blockers = Blockers.of(db, buyer_id)
      raise NotYet, blockers if blockers.any?
    end
    BuyerAccounts.start_confirmation(db, buyer_id:, action:)
  end

  # Everything we hold about the buyer, as gzipped JSON.
  def download(db, buyer_id:, confirmation_id:, code:)
    BuyerAccounts.confirm!(db, buyer_id:, action: "download", confirmation_id:, code:)
    Audit.record(db, action: "personal_data.downloaded", actor_type: "buyer", actor_id: buyer_id, target: "buyer:#{buyer_id}")
    Zlib.gzip(JSON.pretty_generate(Copy.new(db, buyer_id).to_h))
  end

  def schedule_deletion(db, buyer_id:, confirmation_id:, code:)
    BuyerAccounts.confirm!(db, buyer_id:, action: "delete", confirmation_id:, code:)
    Schedule.new(db).add(buyer_id)
    standing(db, buyer_id:)
  end

  # Keeps the account. Nothing happens when no deletion is under way.
  def cancel_deletion(db, buyer_id:)
    Schedule.new(db).cancel(buyer_id)
    standing(db, buyer_id:)
  end

  # Deletes the accounts whose time has come and removes what is too old.
  # Returns the Stripe customers to delete next, [[deletion id, customer id]],
  # and the errors of accounts that could not be deleted.
  def sweep(db)
    Cleanup.new(db).call
    errors = Schedule.new(db).run_due
    [db[DELETIONS].exclude(stripe_customer_id: nil).order(:ended_at).limit(100).select_map(%i[id stripe_customer_id]), errors]
  end

  def deleted_at_stripe(db, deletion_id:)
    raise NotFound, "deletion #{deletion_id} not found" unless Jwallet::Shared::Ids.uuid?(deletion_id)

    db[DELETIONS].where(id: deletion_id).update(stripe_customer_id: nil)
    nil
  end

  # For staff: whether the clean-up runs, and how many accounts are going.
  def overview(db, token:)
    operator = Operators.authenticate(db, token:)
    runs = db[CLEANUPS].to_hash(:rule)
    rules = Cleanup.rules.map do |rule|
      run = runs.fetch(rule.fetch("key"), {})
      Rule.new(key: rule["key"], what: rule["what"], keep: rule["keep"], ran_at: run[:ran_at], removed: run[:removed].to_i,
               removed_total: run[:removed_total].to_i)
    end
    counts = db[DELETIONS].group_and_count(:status).to_hash(:status, :count)
    held = db[DELETIONS].where(status: "SCHEDULED").exclude(held_by: nil).count
    Overview.new(rules:, scheduled: counts["SCHEDULED"].to_i, held:, deleted: counts["DONE"].to_i,
                 may_look_up: may_look_up?(operator))
  end

  # Who a deleted account belonged to, for an administrator with a reason,
  # such as a court's request. Both go to the audit log.
  def kept_identity(db, token:, buyer_id:, reason:, ip: nil)
    operator = Operators.authenticate(db, token:)
    raise NotAllowed, "only an administrator can look this up" unless may_look_up?(operator)

    reason = reason.to_s.strip
    raise InvalidRequest, "give a reason of up to #{MAX_REASON} characters" unless reason.length.between?(1, MAX_REASON)

    facts = Jwallet::Shared::Ids.uuid?(buyer_id) && db[KEPT].where(buyer_id:).get(:facts)
    raise NotFound, "nothing is kept for #{buyer_id}" unless facts

    Audit.record(db, action: "personal_data.identity_looked_up", actor_type: "operator", actor_id: operator["operator_id"], ip:,
                     target: "buyer:#{buyer_id}", details: { actor_name: operator["name"], reason: })
    JSON.parse(Jwallet::Shared::FieldCipher.default.decrypt(facts, context: "kept_identities.facts:#{buyer_id}"))
  end

  def may_look_up?(operator) = Jwallet::Policy.staff(operator["role"]).may?("deleted_accounts.look_up")
  private_class_method :may_look_up?
end
