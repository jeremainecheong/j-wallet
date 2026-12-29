# frozen_string_literal: true

module Jwallet
  module Mailer
    # The pretend inbox MAIL_PROVIDER=inbox delivers to and the web app shows
    # at /inbox. Anyone who can open that page reads every email in it, codes
    # included, so it is for demos only: core serves it only when
    # JWALLET_DEMO_INBOX=1.
    module DemoInbox
      TABLE = Sequel[:integration][:demo_inbox]
      MAX_LIMIT = 100

      module_function

      # Storing the same email twice is a no-op.
      def deliver(db, message)
        db[TABLE].insert_conflict(target: :id).insert(id: message.id, recipient: message.to, sender: message.from,
                                                      subject: message.subject, preview: message.preview,
                                                      html: message.html, text: message.text)
      end

      # Newest first, without bodies.
      def list(db, recipient: nil, limit: 50)
        rows = db[TABLE].reverse(:sent_at).limit(limit.clamp(1, MAX_LIMIT))
        rows = rows.where(recipient: recipient.strip.downcase) unless recipient.to_s.strip.empty?
        rows.select(:id, :recipient, :sender, :subject, :preview, :sent_at).all
      end

      def find(db, id) = Jwallet::Shared::Ids.uuid?(id) ? db[TABLE].where(id:).first : nil
    end
  end
end
