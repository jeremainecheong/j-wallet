# frozen_string_literal: true

module HelpDesk
  # What support staff can do. Everyone may read; people whose role only looks
  # see the address and the name shortened.
  class Staff
    def initialize(db, operator, ip = nil)
      @db = db
      @operator = operator
      @ip = ip
      @store = ThreadStore.new(db)
    end

    # Whoever has waited longest for us comes first; the rest, newest first.
    def list(state:, cursor: nil)
      raise InvalidRequest, "state must be one of #{STATES.join(', ')}" unless STATES.include?(state)

      rows = @db[REQUESTS].where(state:)
      order = state == "OPEN" ? %i[state_since id] : [Sequel.desc(:state_since), Sequel.desc(:id)]
      rows = rows.where(after(cursor, state == "OPEN" ? ">" : "<")) unless cursor.to_s.empty?
      found = rows.order(*order).limit(PAGE + 1).all
      more = found.size > PAGE ? found[PAGE - 1][:id] : nil
      [found.first(PAGE).map { conversation(it) }, more, @db[REQUESTS].where(state: "OPEN").count]
    end

    def find(id)
      row = row!(id)
      audit("help.opened", row)
      whole(row)
    end

    def answer(request_id:, id:, body:, internal: false)
      id = ThreadStore.uuid!(id)
      body = ThreadStore.text(body, MAX_BODY, "message")
      row = acting!(request_id)
      Jwallet::Shared::Db.transaction(@db) do
        row = @store.lock(row[:id])
        next unless @store.add(row[:id], id:, author: "STAFF", body:, operator_id:, internal:)

        tell(row, id, body) unless internal
        audit(internal ? "help.noted" : "help.answered", row)
      end
      whole(row!(row[:id]))
    end

    def close(id)
      row = acting!(id)
      Jwallet::Shared::Db.transaction(@db) do
        closed = @db[REQUESTS].where(id: row[:id]).exclude(state: "CLOSED")
                              .update(state: "CLOSED", state_since: Sequel::CURRENT_TIMESTAMP)
        audit("help.closed", row) if closed == 1
      end
      whole(row!(row[:id]))
    end

    private

    def operator_id = @operator.fetch("operator_id")

    def row!(id)
      (Jwallet::Shared::Ids.uuid?(id) && @db[REQUESTS].where(id:).first) || raise(NotFound, "conversation #{id} not found")
    end

    def acting!(id)
      row = row!(id)
      return row if Jwallet::Policy.staff(@operator["role"]).may?("help.answer")

      audit("help.change_refused", row, role: @operator["role"])
      raise NotAllowed, "your role can read but not answer"
    end

    def after(cursor, sign)
      last = row!(cursor)
      Sequel.lit("(state_since, id) #{sign} (?, ?)", last[:state_since], last[:id])
    end

    # The answer travels encrypted in the queue, like a code, and is erased there once sent.
    def tell(row, message_id, body)
      @db[REQUESTS].where(id: row[:id]).update(state: "ANSWERED", state_since: Sequel::CURRENT_TIMESTAMP)
      secret = @store.read("requests.secret", row[:id], row[:secret])
      Jwallet::Mailer.enqueue(@db, template: "help_reply", to: row[:email], dedupe_key: "help_reply/#{message_id}",
                                   data: { reference: row[:reference] }, secrets: { token: secret, answer: body })
    end

    def whole(row)
      conversation(row).with(messages: @store.messages(row[:id], internal: true),
                             customers: Support::Address.owners(@db, @operator, row[:email]))
    end

    def conversation(row)
      name = @store.readable("requests.name", row[:id], row[:name])
      shown = { email: Support::Address.email(@operator, row[:email]), name: Support::Address.name(@operator, name) }
      Conversation.new(**row.slice(*Customer::PUBLIC), **shown, confirmed: !row[:confirmed_at].nil?)
    end

    def audit(action, row, **details)
      Audit.record(@db, action:, actor_type: "operator", actor_id: operator_id, target: "help:#{row[:id]}", ip: @ip,
                        details: { actor_name: @operator["name"], reference: row[:reference], **details })
    end
  end
end
