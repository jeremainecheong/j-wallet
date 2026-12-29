# frozen_string_literal: true

module Jwallet
  module Mailer
    module Push
      # integration.push_messages: what is to be shown, on which device.
      module Queue
        TABLE = Sequel[:integration][:push_messages]
        PREFERENCES = Choices::TABLE

        module_function

        # Queues one notification for every device of these owners that wants
        # this kind. Returns how many. Queueing the same dedupe_key again adds
        # nothing.
        #
        # plain    {title:, body:}, safe on a lock screen: no amounts, names or notes
        # detailed the same with them, for devices whose owner asked
        # path     what a tap opens
        # tag      a newer notification with the same tag replaces the older
        def enqueue(db, owners:, category:, dedupe_key:, plain:, detailed:, path:, expires_at:, tag: dedupe_key)
          Jwallet::Shared::Db.require_transaction!(db)
          return 0 if expires_at <= Time.now

          off = db[PREFERENCES].where(owner: owners, category:, enabled: false).select(:owner)
          devices = db[Devices::TABLE].where(owner: owners).exclude(owner: off).select_map(%i[id show_details])
          rows = devices.map do |id, details|
            { subscription_id: id, dedupe_key:, category:, expires_at:,
              content: Sequel.cast(JSON.generate({ **(details ? detailed : plain), path:, tag: }), :jsonb) }
          end
          insert(db, rows)
        end

        # So whoever turned it on sees at once what one looks like, and that it arrives.
        def greet(db, device_id)
          insert(db, [{ subscription_id: device_id, dedupe_key: "hello", category: "hello", expires_at: Time.now + 300,
                        content: Sequel.cast(JSON.generate({ title: "Notifications are on",
                                                             body: "This is where you will hear from jwallet.",
                                                             path: nil, tag: "hello" }), :jsonb) }])
        end

        def insert(db, rows)
          return 0 if rows.empty?

          db[TABLE].insert_conflict(target: %i[subscription_id dedupe_key]).returning(:id).multi_insert(rows).size
        end
        private_class_method :insert
      end
    end
  end
end
