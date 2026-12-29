# frozen_string_literal: true

require "jwallet/webhook_dispatcher"

module Jwallet
  module Core
    # Every encrypted column, so bin/encrypt-fields can bring stored values up
    # to date: text from before a column was encrypted, and values under an old
    # key after a rotation. Each value is replaced only if it has not changed
    # since it was read, so this can run while the app does.
    class SealedFields
      Column = Data.define(:table, :id, :name, :cipher) do
        def context(id) = "#{table.column}.#{name}:#{id}"
      end

      def self.columns
        fields = Jwallet::Shared::FieldCipher.default
        [
          Column.new(Sequel[:identity][:buyer_profiles], :buyer_id, :first_name, fields),
          Column.new(Sequel[:identity][:buyer_profiles], :buyer_id, :last_name, fields),
          Column.new(Sequel[:onboarding][:people], :id, :first_name, fields),
          Column.new(Sequel[:onboarding][:people], :id, :last_name, fields),
          Column.new(Sequel[:ops][:operators], :id, :totp_secret, fields),
          Column.new(Sequel[:help_desk][:requests], :id, :name, fields),
          Column.new(Sequel[:help_desk][:requests], :id, :secret, fields),
          Column.new(Sequel[:help_desk][:messages], :id, :body, fields),
          Column.new(Sequel[:personal_data][:kept_identities], :buyer_id, :facts, fields),
          Column.new(Sequel[:integration][:merchant_webhook_endpoints], :id, :secret, WebhookDispatcher.secrets)
        ]
      end

      # Tables that keep name_tokens beside first_name and last_name.
      PEOPLE = { Sequel[:identity][:buyer_profiles] => :buyer_id, Sequel[:onboarding][:people] => :id }.freeze

      BATCH = 500
      REPLIES = Sequel[:integration][:idempotency_requests]

      def initialize(db) = @db = db

      Count = Struct.new(:rewritten, :unreadable) do
        def to_s = "#{rewritten} rewritten, #{unreadable} unreadable"
      end

      # What was done, by column. Unreadable values, whose key is not listed
      # any more, are left as they are.
      def refresh
        counts = self.class.columns.to_h { |column| ["#{column.table.column}.#{column.name}", refresh_column(column)] }
        PEOPLE.each { |table, id| counts["#{table.column}.name_tokens"] = refresh_name_tokens(table, id) }
        counts.merge("idempotency_requests.secret" => refresh_replies)
      end

      private

      def refresh_column(column)
        count = Count.new(0, 0)
        each_row(column.table, column.id, column.name) do |id, value|
          reseal(column.cipher, value, column.context(id), count) do |sealed|
            @db[column.table].where(column.id => id, column.name => value).update(column.name => sealed)
          end
        end
        count
      end

      def each_row(table, id, *columns, &)
        last = nil
        loop do
          scope = @db[table].order(id).limit(BATCH)
          scope = scope.where { Sequel[id] > last } if last
          rows = scope.select_map([id, *columns])
          rows.each(&)
          return if rows.size < BATCH

          last = rows.last.first
        end
      end

      # The words support finds people by, made from the names above.
      def refresh_name_tokens(table, id_column)
        count = Count.new(0, 0)
        index = Jwallet::Shared::NameIndex.default
        each_row(table, id_column, :first_name, :last_name, stored_tokens) do |id, first, last, tokens|
          next if index.current?(tokens&.split)

          names = { first_name: first, last_name: last }
          plain = names.map do |name, value|
            Jwallet::Shared::FieldCipher.default.read(value, context: "#{table.column}.#{name}:#{id}")
          end
          count.rewritten += @db[table].where(id_column => id, **names).update(name_tokens: index.column(*plain))
        rescue Jwallet::Shared::FieldCipher::Undecryptable
          count.unreadable += 1
        end
        count
      end

      # Read as text: the connection has no array type.
      def stored_tokens = Sequel.function(:array_to_string, :name_tokens, " ").as(:name_tokens)

      # A stored reply to "create webhook endpoint" repeats the secret.
      def refresh_replies
        count = Count.new(0, 0)
        replies = @db[REPLIES].where(operation: "webhook_endpoints.create", status: "DONE")
        fields = %w[id secret].map { |name| Sequel.lit("response->>?", name).as(name.to_sym) }
        replies.select_map([:actor, :idem_key, *fields]).each do |actor, idem_key, id, secret|
          reseal(WebhookDispatcher.secrets, secret, WebhookDispatcher::Endpoints.secret_context(id), count) do |sealed|
            replies.where(actor:, idem_key:)
                   .update(response: Sequel.lit("jsonb_set(response, ARRAY['secret'], ?::JSONB)", JSON.generate(sealed)))
          end
        end
        count
      end

      # Yields the value under the newest key, unless it already is.
      def reseal(cipher, value, context, count)
        return if value.nil? || cipher.current?(value)

        count.rewritten += yield(cipher.encrypt(cipher.read(value, context:), context:))
      rescue Jwallet::Shared::FieldCipher::Undecryptable
        count.unreadable += 1
      end
    end
  end
end
