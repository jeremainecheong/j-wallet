# frozen_string_literal: true

# Questions people send from the help centre, and the conversation that
# follows. Whoever writes may have no account: we mail a link to the address
# they gave, and its secret opens their conversation. Staff answer from the
# ops console; each of their calls takes their session, and opening or
# answering a conversation goes to the audit log.
module HelpDesk
  REQUESTS = Sequel[:help_desk][:requests]
  MESSAGES = Sequel[:help_desk][:messages]

  TOPICS = %w[payment wallet sign_in shop privacy other].freeze
  STATES = %w[OPEN ANSWERED CLOSED].freeze
  # May write to customers and close. The others only read.
  ACTING_ROLES = %w[OPERATOR ADMIN].freeze
  MAX_BODY = 4_000
  MAX_NAME = 100
  MAX_MESSAGES = 200
  # New conversations one address may start in an hour. Each one mails it.
  HOURLY = 5
  PAGE = 25

  class InvalidRequest < StandardError; end
  class NotFound < StandardError; end
  class NotAllowed < StandardError; end
  class TooMany < StandardError; end

  # One conversation. email, name, confirmed and customers are for staff.
  Conversation = Data.define(:id, :reference, :topic, :state, :created_at, :state_since, :messages, :email, :name,
                             :confirmed, :customers) do
    def initialize(messages: [], email: "", name: "", confirmed: false, customers: [], **) = super
  end
  Message = Data.define(:id, :author, :body, :created_at, :internal, :staff_name)

  module_function

  # Once per id. Returns the reference.
  def ask(db, id:, email:, topic:, body:, name: "") = Customer.new(db).ask(id:, email:, topic:, body:, name:)
  def open_link(db, secret:) = Customer.new(db).read(secret)
  def reply(db, secret:, id:, body:) = Customer.new(db).reply(secret:, id:, body:)

  # Returns [conversations, next cursor or nil, how many wait for us].
  def list(db, token:, state: "OPEN", cursor: nil)
    Staff.new(db, Operators.authenticate(db, token:)).list(state:, cursor:)
  end

  def find(db, token:, id:, ip: nil) = Staff.new(db, Operators.authenticate(db, token:), ip).find(id)

  # Writes to the customer, or a note between staff when internal. Once per id.
  def answer(db, token:, request_id:, id:, body:, internal: false, ip: nil)
    Staff.new(db, Operators.authenticate(db, token:), ip).answer(request_id:, id:, body:, internal:)
  end

  def close(db, token:, id:, ip: nil) = Staff.new(db, Operators.authenticate(db, token:), ip).close(id)
end
