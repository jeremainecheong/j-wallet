# frozen_string_literal: true

module HelpDesk
  # Reads and writes conversations. What people wrote, who they are and the
  # secret in their link are encrypted.
  class ThreadStore
    def initialize(db)
      @db = db
    end

    # Adds a message once per id, inside the caller's transaction, which holds
    # the conversation's row. False when it was already there.
    def add(request_id, id:, author:, body:, operator_id: nil, internal: false)
      if (found = @db[MESSAGES].where(id:).get(:request_id))
        raise InvalidRequest, "this id is used by another conversation" unless found == request_id

        return false
      end
      raise TooMany, "this conversation is too long; start a new one" if @db[MESSAGES].where(request_id:).count >= MAX_MESSAGES

      @db[MESSAGES].insert(id:, request_id:, author:, operator_id:, internal:, body: seal("messages.body", id, body))
      true
    end

    def lock(id) = Jwallet::Shared::Ids.uuid?(id) ? @db[REQUESTS].where(id:).for_update.first : nil
    def by_secret(secret) = @db[REQUESTS].where(secret_digest: self.class.digest(secret))
    def seal(column, id, text) = cipher.encrypt(text, context: "#{column}:#{id}")
    def read(column, id, value) = value && cipher.decrypt(value, context: "#{column}:#{id}")

    # A value whose key is gone is left out, so the rest can still be read.
    def readable(column, id, value)
      read(column, id, value).to_s
    rescue Jwallet::Shared::FieldCipher::Undecryptable
      ""
    end

    # internal: whether to include the notes between staff.
    def messages(request_id, internal: false)
      rows = @db[MESSAGES].left_join(Sequel[:ops][:operators].as(:staff), id: :operator_id).where(request_id:)
      rows = rows.where(internal: false) unless internal
      columns = %i[id author body created_at internal].map { Sequel[:messages][it] }
      rows.order(Sequel[:messages][:created_at], Sequel[:messages][:id])
          .select(*columns, Sequel[:staff][:name].as(:staff_name)).map do |row|
        body = readable("messages.body", row[:id], row[:body])
        Message.new(**row, body:, staff_name: internal ? row[:staff_name].to_s : "")
      end
    end

    def self.digest(secret) = Digest::SHA256.hexdigest(secret.to_s)

    def self.text(value, max, name)
      value = value.to_s.unicode_normalize(:nfc).gsub(/\r\n?/, "\n").delete("\u0000").strip
      raise InvalidRequest, "#{name} is required" if value.empty?
      raise InvalidRequest, "#{name} must be at most #{max} characters" if value.length > max

      value
    end

    def self.uuid!(id)
      raise InvalidRequest, "id must be a UUID" unless Jwallet::Shared::Ids.uuid?(id)

      id.downcase
    end

    private

    def cipher = Jwallet::Shared::FieldCipher.default
  end
end
