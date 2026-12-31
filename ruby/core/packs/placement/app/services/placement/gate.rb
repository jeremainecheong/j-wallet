# frozen_string_literal: true

module Placement
  # Opens and closes a shop on a cluster. There is no transaction across two
  # clusters, so the order of steps and the version numbers keep the rule that
  # at most one is open, whoever stops halfway and whoever else steps in:
  #
  #   switch v:  close(from, v)  ...copy the rest...  open(to, v)
  #   undo:      take v on `to`, so that open(to, v) can no longer happen,
  #              then open `from` again with v + 1
  #
  # Taking and opening the same number exclude each other in one row on one
  # cluster. proofs/Moves.tla checks every order of these steps, also with
  # a mover that sleeps through somebody else's switch and then goes on.
  class Gate
    GATES = Sequel[:placement][:gates]
    MERCHANTS = Sequel[:onboarding][:merchants]

    class Refused < StandardError; end

    # clusters: the ones the shop can be on, when that is known. Others need not answer then.
    def initialize(home, merchant_id, clusters: Clusters.all(home))
      @home = home
      @merchant_id = merchant_id
      @clusters = clusters
    end

    # [open on `cluster`?, its gate row or nil]
    def state(cluster)
      open = cluster.db[MERCHANTS].where(id: @merchant_id).get(:lives_here)
      [open == true, row(cluster.db)]
    end

    # The cluster that is open now, or nil. Raises when one that is silent may be it.
    def live
      open, silent = Clusters.ask(@clusters) { it if it.db[MERCHANTS].where(id: @merchant_id).get(:lives_here) }
      raise silent if open.empty? && silent

      open.first
    end

    def next_version(*clusters) = clusters.map { row(it.db)&.fetch(:version) || 0 }.max + 1

    # Payments under way hold the merchant row FOR SHARE, so this waits for
    # them, and everybody after them sees it closed. Returns the moment on the
    # cluster's clock from which nothing about the shop changes any more.
    def close(from, to:, version:)
      # What changes on `to` from here on is brought back to `from`. Noted
      # in the closing transaction, so that only the switch that counts sets it.
      back = to.db.get(Clusters::NOW)
      Jwallet::Shared::Db.transaction(from.db) do |db|
        merchant = db[MERCHANTS].where(id: @merchant_id).for_update.first
        raise Refused, "the shop is not open on #{from.name}" unless merchant&.fetch(:lives_here)

        take(db, version, moving_to: to.name) or raise Refused, "somebody else is switching this shop"
        db[MERCHANTS].where(id: @merchant_id).update(lives_here: false)
        Copy.new(db, nil, @merchant_id).begin!("sales", back)
      end
      from.db[GATES].where(merchant_id: @merchant_id).get(Sequel.cast(Sequel.lit("crdb_internal_mvcc_timestamp"), :string))
    end

    def open(to, version:)
      Jwallet::Shared::Db.transaction(to.db) do |db|
        take(db, version, moving_to: nil) or raise Refused, "the switch was undone"
        # Not a copy any more: a mover that still thinks so finds nothing to go on from.
        Copy.new(db, nil, @merchant_id).end!
        db[MERCHANTS].where(id: @merchant_id).update(lives_here: true)
      end
    end

    # Ends a switch that was left halfway. Safe to call at any time and from
    # several places at once. Returns the name of the open cluster, or nil
    # when somebody else is at it.
    def undo
      states, silent = Clusters.ask(@clusters) { [it, *state(it)] }
      open = states.find { |_, live, _| live }
      return open.first.name if open
      # The one that does not answer may be open. Nobody may guess.
      raise silent if silent

      from, _, gate = states.select { |_, _, row| row&.fetch(:moving_to) }.max_by { |_, _, row| row[:version] }
      return unless from

      to = Clusters.named(@home, gate[:moving_to])
      return unless burned?(to, gate[:version])

      reopen(from, gate[:version])
    end

    private

    def row(db) = db[GATES].where(merchant_id: @merchant_id).first

    # Claims a version number on this cluster. False when it, or a later one, is taken.
    def take(db, version, moving_to:)
      db[GATES].insert_conflict(target: :merchant_id, update: { version:, moving_to:, changed_at: Sequel::CURRENT_TIMESTAMP },
                                update_where: Sequel[:gates][:version] < version)
               .returning(:version).insert(merchant_id: @merchant_id, version:, moving_to:).any?
    end

    # Whether `to` can never open with this version: we took it just now, or
    # somebody undoing the same switch did.
    def burned?(to, version)
      Jwallet::Shared::Db.transaction(to.db) do |db|
        next true if db[MERCHANTS].where(id: @merchant_id).empty? # never copied, so nothing to open
        next true if take(db, version, moving_to: nil)

        open = db[MERCHANTS].where(id: @merchant_id).get(:lives_here)
        !open && row(db)[:version] == version
      end
    end

    def reopen(from, version)
      Jwallet::Shared::Db.transaction(from.db) do |db|
        next unless db[GATES].where(merchant_id: @merchant_id, version:).for_update.first

        take(db, version + 1, moving_to: nil)
        Copy.new(db, nil, @merchant_id).end!
        db[MERCHANTS].where(id: @merchant_id).update(lives_here: true)
        from.name
      end
    end
  end
end
