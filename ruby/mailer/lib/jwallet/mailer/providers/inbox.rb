# frozen_string_literal: true

module Jwallet
  module Mailer
    module Providers
      # Delivers to the demo inbox in our own database. Reaches nobody.
      class Inbox
        def initialize(db) = @db = db

        def name = "inbox"
        def external? = false
        # The email id is the inbox's primary key, so it is remembered for good.
        def idempotency_window = Float::INFINITY

        def deliver(message)
          DemoInbox.deliver(@db, message)
          message.id
        end
      end
    end
  end
end
