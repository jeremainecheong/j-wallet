# frozen_string_literal: true

module HelpDesk
  # What the person who needs help can do.
  class Customer
    # Nothing that is easily misread or misheard.
    LETTERS = "23456789ACDEFGHJKMNPQRTUVWXY".chars.freeze
    PUBLIC = %i[id reference topic state created_at state_since].freeze

    def initialize(db)
      @db = db
      @store = ThreadStore.new(db)
    end

    def ask(id:, email:, topic:, body:, name: "")
      id = ThreadStore.uuid!(id)
      email = address!(email)
      raise InvalidRequest, "topic must be one of #{TOPICS.join(', ')}" unless TOPICS.include?(topic)

      body = ThreadStore.text(body, MAX_BODY, "message")
      name = name.to_s.gsub(/[[:cntrl:][:space:]]+/, " ").strip[0, MAX_NAME]
      Jwallet::Shared::Db.transaction(@db) do
        known = @db[REQUESTS].where(id:).first
        next known[:email] == email ? known[:reference] : raise(InvalidRequest, "this id is already used") if known

        start(id, email, topic, name).tap { @store.add(id, id:, author: "CUSTOMER", body:) }
      end
    end

    def read(secret)
      row = @store.by_secret(secret).first or raise NotFound, "this link does not open anything"
      @store.by_secret(secret).where(confirmed_at: nil).update(confirmed_at: Sequel::CURRENT_TIMESTAMP) unless row[:confirmed_at]
      Conversation.new(**row.slice(*PUBLIC), messages: @store.messages(row[:id]))
    end

    def reply(secret:, id:, body:)
      id = ThreadStore.uuid!(id)
      body = ThreadStore.text(body, MAX_BODY, "message")
      Jwallet::Shared::Db.transaction(@db) do
        row = @store.by_secret(secret).for_update.first or raise NotFound, "this link does not open anything"
        next unless @store.add(row[:id], id:, author: "CUSTOMER", body:)

        # Somebody already waiting keeps their place in the line.
        waiting = row[:state] == "OPEN" ? {} : { state_since: Sequel::CURRENT_TIMESTAMP }
        @db[REQUESTS].where(id: row[:id]).update(state: "OPEN", **waiting)
      end
      read(secret)
    end

    private

    def address!(email)
      email = email.to_s.strip.downcase
      raise InvalidRequest, "enter a valid email address" unless Jwallet::Mailer::Queue.address?(email)

      email
    end

    def start(id, email, topic, name)
      recent = @db[REQUESTS].where(email:).where(Sequel.lit("created_at > now() - INTERVAL '1 hour'")).count
      raise TooMany, "too many questions from this address; wait an hour or reply to the last email" if recent >= HOURLY

      secret = SecureRandom.urlsafe_base64(24)
      reference = new_reference
      @db[REQUESTS].insert(id:, reference:, topic:, email:, name: name.empty? ? nil : @store.seal("requests.name", id, name),
                           secret: @store.seal("requests.secret", id, secret), secret_digest: ThreadStore.digest(secret))
      Jwallet::Mailer.enqueue(@db, template: "help_received", to: email, dedupe_key: "help_received/#{id}",
                                   data: { reference: }, secrets: { token: secret })
      reference
    end

    def new_reference
      loop do
        reference = "H-#{Array.new(6) { LETTERS[SecureRandom.random_number(LETTERS.size)] }.join}"
        return reference if @db[REQUESTS].where(reference:).empty?
      end
    end
  end
end
