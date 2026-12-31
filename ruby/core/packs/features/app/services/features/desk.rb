# frozen_string_literal: true

require "securerandom"

module Features
  # What staff see and change. Every change is in the feature's history and in
  # the audit log, in the same transaction.
  class Desk
    ACTIONS = %w[STOP START PERCENTAGE SHOP_ON SHOP_OFF SHOP_CLEAR].freeze
    MAX_NOTE = 500
    # Every process keeps them all in memory. Beyond that, use a percentage.
    MOST_SHOPS = 1_000
    LATEST = 50
    AUTOMATIC = { "operator_id" => nil, "name" => "jwallet", "role" => "ADMIN" }.freeze

    # on and because are about the shop that was asked about, else nil.
    Entry = Data.define(:feature, :switch, :shops_on, :shops_off, :updated_at, :on, :because)
    Shop = Data.define(:merchant_id, :name, :mode, :enabled)
    Change = Data.define(:id, :action, :merchant_id, :shop_name, :percentage, :by, :note, :created_at)
    Page = Data.define(:entry, :may_act, :shops, :changes)

    # Turns it off for one shop, or for everybody when merchant_id is nil.
    # Several processes may see the same trouble; the first one does it.
    def self.stop_by_itself(db, key, merchant_id, failures:)
      note = "#{failures} requests failed within a minute"
      changed = new(db, AUTOMATIC).write(key, merchant_id ? "SHOP_OFF" : "STOP", merchant_id:, note:)
      Live.refresh
      Features.observer.stopped(key, merchant_id:) if changed
    end

    def initialize(db, operator, ip = nil)
      @db = db
      @operator = operator
      @ip = ip
    end

    def list(merchant_id)
      Merchants.find!(@db, merchant_id) if merchant_id
      now = snapshot
      times = @db[SWITCHES].as_hash(:key, :updated_at)
      Catalog::ALL.map { entry(now, it, times[it.key], merchant_id) }
    end

    def page(key)
      feature = Catalog.find!(key)
      updated_at = @db[SWITCHES].where(key:).get(:updated_at)
      Page.new(entry: entry(snapshot, feature, updated_at), may_act: may_act?, shops: shops(key), changes: changes(key))
    end

    def change(key, action, version:, merchant_id:, percentage:, note:)
      Catalog.find!(key)
      raise InvalidRequest, "action must be one of #{ACTIONS.join(', ')}" unless ACTIONS.include?(action)
      raise InvalidRequest, "percentage must be between 0 and 100" if action == "PERCENTAGE" && !(0..100).cover?(percentage)

      note = note.to_s.strip
      raise InvalidRequest, "a note has at most #{MAX_NOTE} characters" if note.length > MAX_NOTE

      merchant_id = action.start_with?("SHOP") ? Merchants.find!(@db, merchant_id.to_s)[:id] : nil
      allowed!(key, action)
      write(key, action, merchant_id:, note:, version:, percentage: (percentage if action == "PERCENTAGE"))
      # This process knows at once, the others within half a second.
      Live.refresh
      page(key)
    end

    # Returns true when it changed something, else nil.
    def write(key, action, merchant_id: nil, percentage: nil, note: "", version: nil)
      Jwallet::Shared::Db.transaction(@db) do
        # Changes take turns here, so none has to be tried again. A stop must not fail for lack of luck.
        value = SecureRandom.uuid
        @db[STAMP].insert_conflict(target: :id, update: { value: }).insert(id: 1, value:)
        @db[SWITCHES].insert_conflict.insert(key:, percentage: Catalog.fetch(key).percentage, version: 0)
        row = @db[SWITCHES].where(key:).first
        raise Sequel::Rollback unless apply(row, action, merchant_id, percentage, version)

        now = Sequel::CURRENT_TIMESTAMP
        @db[SWITCHES].where(key:).update(version: Sequel[:version] + 1, updated_at: now)
        @db[CHANGES].insert(key:, action:, merchant_id:, percentage:, note:, operator_id: @operator["operator_id"])
        audit("feature.#{action.downcase}", key, { merchant_id:, percentage: }.compact)
        true
      end
    end

    def may_act? = !@operator.nil? && Jwallet::Policy.staff(@operator.fetch("role")).may?("features.change")

    private

    # Not the memory of this process, which may be half a second old.
    def snapshot = Snapshot.parse(**@db.fetch(Live::ALL_SQL).first)

    def allowed!(key, action)
      return if may_act?

      audit("feature.change_refused", key, { action: })
      raise NotAllowed, "your role can look but not change a switch"
    end

    # Returns whether it was different before.
    def apply(row, action, merchant_id, percentage, version)
      this = @db[SWITCHES].where(key: row[:key])
      case action
      when "STOP" then !row[:stopped] && this.update(stopped: true)
      when "START" then row[:stopped] && current!(row, version) && this.update(stopped: false)
      when "PERCENTAGE" then row[:percentage] != percentage && current!(row, version) && this.update(percentage:)
      when "SHOP_CLEAR" then @db[SHOPS].where(key: row[:key], merchant_id:).delete.positive?
      else decide(row[:key], merchant_id, action == "SHOP_ON")
      end
    end

    # Turning more on is decided by looking at the page, so the page has to be
    # right. Turning off is always fine.
    def current!(row, version)
      return true if version.nil? || version == row[:version]

      raise Changed, "somebody changed this switch a moment ago; look at it again"
    end

    def decide(key, merchant_id, enabled)
      known = @db[SHOPS].where(key:, merchant_id:).get(:enabled)
      return false if known == enabled
      if known.nil? && @db[SHOPS].where(key:).count >= MOST_SHOPS
        raise InvalidRequest, "at most #{MOST_SHOPS} shops can be chosen one by one; use a percentage"
      end

      @db[SHOPS].insert_conflict(target: %i[key merchant_id], update: { enabled: }).insert(key:, merchant_id:, enabled:)
      true
    end

    def entry(now, feature, updated_at, merchant_id = nil)
      switch = now.switch(feature.key)
      about = { on: nil, because: nil }
      about = { on: now.on?(feature.key, merchant_id), because: now.because(feature.key, merchant_id) } if merchant_id
      Entry.new(feature:, switch:, shops_on: switch.shops.values.count(true), shops_off: switch.shops.values.count(false),
                updated_at: (updated_at if switch.version.positive?), **about)
    end

    def shops(key)
      @db[SHOPS].join(Merchants::TABLE.as(:m), id: :merchant_id).where(key:).order(Sequel.desc(:enabled), :name, :merchant_id)
                .select_map([:merchant_id, Sequel[:m][:name], Sequel[:m][:mode], :enabled])
                .map { |merchant_id, name, mode, enabled| Shop.new(merchant_id:, name:, mode:, enabled:) }
    end

    def changes(key)
      c = Sequel[:c]
      @db[CHANGES.as(:c)].where(key:).left_join(Merchants::TABLE.as(:m), id: c[:merchant_id])
                         .left_join(Operators::TABLE.as(:o), id: c[:operator_id])
                         .reverse(c[:created_at]).limit(LATEST)
                         .select(c[:id], :action, c[:merchant_id], Sequel[:m][:name].as(:shop_name), :percentage,
                                 Sequel[:o][:name].as(:by), c[:note], c[:created_at]).map { Change.new(**it) }
    end

    def audit(action, key, details)
      Audit.record(@db, action:, actor_type: @operator["operator_id"] ? "operator" : "service",
                        actor_id: @operator["operator_id"] || "features", target: "feature:#{key}", ip: @ip,
                        details: { actor_name: @operator["name"], **details })
    end
  end
end
