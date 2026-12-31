# frozen_string_literal: true

# Which shops have a feature. Staff switch one on for a shop, then for a share
# of all shops, then for everybody, and off again at once when it misbehaves
# (docs/architecture/0027-features-have-switches.md).
#
# Asking costs no database query: each process keeps all switches in memory
# and looks for changes twice a second (Live).
#
#   Features.require!("deals", merchant_id)            # raises Features::Off
#   return [] unless Features.use?("deals", merchant_id)
#
# Rules for whoever adds one:
# - Ask where something new begins: a sale, a sign-up, a message. Never where
#   it ends. What people already hold, owe or are owed works with the switch
#   off, and so do refunds.
# - Ask inside Idempotency's block, so that a repeated request gets the answer
#   it had before, whatever the switch says now.
# - Ask once for one piece of work, so that it cannot change half way.
# - Name it in Catalog. A new feature starts at 0 percent.
#
# use? and require! also note that the request depends on the feature. When
# such requests keep failing for a reason nobody foresaw, the switch turns
# itself off (Watch).
module Features
  SWITCHES = Sequel[:features][:switches]
  SHOPS = Sequel[:features][:shops]
  STAMP = Sequel[:features][:stamp]
  CHANGES = Sequel[:features][:changes]

  # May change a switch. The others only look.
  ACTING_ROLES = %w[OPERATOR ADMIN].freeze

  class InvalidRequest < StandardError; end
  class NotFound < StandardError; end
  # The operator's role may not do this.
  class NotAllowed < StandardError; end
  # Somebody else changed the switch since the page was opened.
  class Changed < StandardError; end

  # The shop does not have the feature now.
  class Off < StandardError
    attr_reader :key

    def initialize(key)
      @key = key
      super("#{Catalog.fetch(key).name.downcase} are switched off for this shop at the moment")
    end
  end

  @observer = nil

  class << self
    # Told about each request that used a feature (used), each switch that
    # turned itself off (stopped) and trouble reading them (failed). The server
    # counts them.
    attr_writer :observer

    def observer = @observer || Silent
  end

  module_function

  # Whether the shop has it.
  def on?(key, merchant_id) = Live.snapshot.on?(Catalog.fetch(key).key, merchant_id)

  # The same for a request that goes on to use it.
  def use?(key, merchant_id)
    on = on?(key, merchant_id)
    Watch.note(key, merchant_id) if on
    on
  end

  def require!(key, merchant_id)
    use?(key, merchant_id) or raise Off, key
  end

  # Whether any shop may have it, for work done for many shops at once.
  def any?(key) = Live.snapshot.any?(Catalog.fetch(key).key)

  # For one way of doing something that has another to fall back on. The block's
  # failure counts against the feature, and what comes after it does not.
  def trying(key)
    Watch.note(key, nil)
    yield.tap { Watch.done(key) }
  end

  # The features a shop does not have now, for its dashboard.
  def missing(merchant_id) = Catalog::ALL.reject { on?(it.key, merchant_id) }

  # ---- For staff ----------------------------------------------------------

  # Every feature and its switch, and whether the operator may change them:
  # [[Desk::Entry], may_act]. With merchant_id each also says whether that shop
  # has it, and why.
  def list(db, token:, merchant_id: nil)
    desk = Desk.new(db, Operators.authenticate(db, token:))
    [desk.list(merchant_id), desk.may_act?]
  end

  # One feature with the shops decided about one by one, and its latest changes.
  def open(db, token:, key:)
    Desk.new(db, Operators.authenticate(db, token:)).page(key)
  end

  # action is one of Desk::ACTIONS. version is that of the switch on the page
  # where the operator decided; stopping never asks for it. Doing the same
  # twice changes nothing the second time. Returns what open does.
  def change(db, token:, key:, action:, ip: nil, version: nil, merchant_id: nil, percentage: nil, note: "")
    Desk.new(db, Operators.authenticate(db, token:), ip).change(key, action, version:, merchant_id:, percentage:, note:)
  end

  # The same three for bin/feature, where operator is a row of Operators.list.
  def desk(db, operator = nil)
    Desk.new(db, operator && { "operator_id" => operator[:id], "name" => operator[:name], "role" => operator[:role] })
  end

  # Listens to nothing.
  module Silent
    module_function

    def used(_key, **) = nil
    def stopped(_key, **) = nil
    def failed(_error) = nil
    def read = nil
  end
end
