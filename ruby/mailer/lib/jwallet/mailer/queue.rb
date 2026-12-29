# frozen_string_literal: true

module Jwallet
  module Mailer
    # integration.emails: what is to be sent, and what became of it.
    module Queue
      TABLE = Sequel[:integration][:emails]
      # Where the addresses of deleted accounts end. Nothing is sent there.
      NOBODY = "deleted.invalid"
      ADDRESS = /\A[^@\s,<>]+@[^@\s,<>]+\z/

      module_function

      # Queues one email inside the caller's transaction. Returns its id, or
      # nil when dedupe_key was already queued, the owner turned this
      # category off or their account is deleted.
      #
      # template   a name in Templates; its required data is checked here, so
      #            a mistake fails the caller's test, not the sender
      # to         one address
      # dedupe_key one email is ever sent per key, so name the thing it is
      #            about: "receipt/<order id>"
      # owner      "buyer:<id>" or "merchant:<id>", whose preferences apply
      # secrets    codes and link tokens: encrypted, erased once sent
      # expires_at not sent after this
      def enqueue(db, template:, to:, dedupe_key:, owner: nil, data: {}, secrets: {}, expires_at: nil)
        Jwallet::Shared::Db.require_transaction!(db)
        template = Templates.fetch(template)
        to = to.to_s.strip.downcase
        raise ArgumentError, "invalid recipient" unless address?(to)

        return nil if to.end_with?("@#{NOBODY}")

        data = data.transform_keys(&:to_s)
        secrets = secrets.transform_keys(&:to_s)
        check!(template, data, secrets)
        return nil unless Preferences.wants?(db, owner, template.category)

        db[TABLE].insert_conflict(target: :dedupe_key).returning(:id).insert(
          dedupe_key:, template: template.name, category: template.category.name, priority: template.category.priority,
          recipient: to, owner:, data: Sequel.cast(JSON.generate(data), :jsonb),
          secrets: secrets.empty? ? nil : Sequel.blob(Vault.seal(secrets, context: dedupe_key)), expires_at:
        ).first&.fetch(:id)
      end

      def address?(text) = text.length <= 254 && ADDRESS.match?(text)

      # Puts a FAILED email back in the queue. An email whose secrets were
      # erased cannot be rebuilt; its owner asks for a new code instead.
      def retry_failed(db, id)
        return false unless Jwallet::Shared::Ids.uuid?(id)

        with_secrets = Templates::ALL.values.reject { it.secrets.empty? }.map(&:name)
        db[TABLE].where(id:, status: "FAILED").exclude(template: with_secrets)
                 .update(status: "PENDING", next_attempt_at: Sequel::CURRENT_TIMESTAMP, in_doubt_since: nil) == 1
      end

      def stats(db)
        pending = db[TABLE].where(status: "PENDING")
        { counts: db[TABLE].group_and_count(:status).to_h { [it[:status].downcase, it[:count]] },
          oldest_pending_seconds: pending.get(Sequel.lit("extract(epoch FROM now() - min(created_at))"))&.to_f&.round(1) }
      end

      def check!(template, data, secrets)
        missing = (template.needs - data.keys) + (template.secrets - secrets.keys)
        raise ArgumentError, "#{template.name} email needs #{missing.join(', ')}" unless missing.empty?

        misplaced = template.secrets & data.keys
        raise ArgumentError, "pass #{misplaced.join(', ')} in secrets, not data" unless misplaced.empty?
      end
      private_class_method :check!
    end
  end
end
