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
          Column.new(Sequel[:integration][:merchant_webhook_endpoints], :id, :secret, WebhookDispatcher.secrets)
        ]
      end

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
        counts.merge("idempotency_requests.secret" => refresh_replies)
      end

      private

      def refresh_column(column)
        count = Count.new(0, 0)
        each_row(column) do |id, value|
          reseal(column.cipher, value, column.context(id), count) do |sealed|
            @db[column.table].where(column.id => id, column.name => value).update(column.name => sealed)
          end
        end
        count
      end

      def each_row(column, &)
        last = nil
        loop do
          scope = @db[column.table].order(column.id).limit(BATCH)
          scope = scope.where { Sequel[column.id] > last } if last
          rows = scope.select_map([column.id, column.name])
          rows.each(&)
          return if rows.size < BATCH

          last = rows.last.first
        end
      end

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
