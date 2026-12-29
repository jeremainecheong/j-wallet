# frozen_string_literal: true

module Jwallet
  module Demo
    # What people asked support in the last days, and what Nadia answered.
    # Written after the story, through core, then dated.
    class HelpQuestions
      EMAILS = Mailer::Queue::TABLE
      HOUR = 3600
      INES = Catalog::INES
      # hours: before the end. says: [hours later, who, words], who being them, us or note.
      ASKED = [
        { hours: 212, email: "theo.lindqvist@post.example", name: "Theo Lindqvist", topic: "sign_in", closed: true, says: [
          [0, :them, "I got a new phone and it does not open my wallet with my face any more. Did I lose my money?"],
          [0.6, :us, "Hello Theo,\n\nYour money is safe, it was never on the phone. Sign in with a code from your email, then " \
                     "turn quick unlock on again under Account. Remove the old phone there too."],
          [1.1, :them, "That worked, thank you!"]
        ] },
        { hours: 53, email: INES.email, name: INES.name, topic: "payment", says: [
          [0, :them, "Fern & Field said they refunded a bag of beans, but I paid half by card and half from my balance. " \
                     "Where does the money go?"],
          [2.3, :note, "Both parts are out. Card half can take the bank up to ten days."],
          [2.4, :us, "Hello Ines,\n\nEach half goes back where it came from. The part from your balance is in your wallet " \
                     "already. Your bank shows the card part within five to ten days."]
        ] },
        { hours: 7.5, email: Catalog.shop("quillfeather").email, name: "Linus Okafor-Reed", topic: "shop", says: [
          [0, :them, "We are changing banks next week. Will a payout that is already on its way go to the old account?"],
          [0.4, :note, "Next payout leaves tomorrow. Check that it lands before telling them to switch."]
        ] },
        { hours: 2.2, email: "p.marsh@post.example", name: "", topic: "payment", says: [
          [0, :them, "I paid the market stall by card without an account and lost the receipt. Can you send it to me again?"]
        ] },
        { hours: 0.7, email: "priya.ravenhill@post.example", name: "Priya Ravenhill", topic: "wallet", says: [
          [0, :them, "My bank top-up says it is on its way since Friday. Is that normal?"]
        ] }
      ].freeze

      def initialize(db, admin, ends_at:)
        @db = db
        @admin = admin
        @ends_at = Time.at(ends_at)
      end

      def write = ASKED.each { tell(it) }

      private

      def tell(question)
        id = SecureRandom.uuid
        asked_at = @ends_at - (question[:hours] * HOUR)
        dates = question[:says].to_h do |later, who, words|
          at = asked_at + (later * HOUR)
          [say(id, question, who, words).tap { |said| deliver(said, at) }, at]
        end
        HelpDesk.close(@db, token:, id:) if question[:closed]
        dates.each { |message_id, at| @admin[HelpDesk::MESSAGES].where(id: message_id).update(created_at: at) }
        @admin[HelpDesk::REQUESTS].where(id:).update(created_at: asked_at, state_since: dates.values.last)
      end

      # Returns the message's id. The first message has the conversation's.
      def say(id, question, who, body)
        key = SecureRandom.uuid
        if @admin[HelpDesk::REQUESTS].where(id:).empty?
          HelpDesk.ask(@db, id:, body:, **question.slice(:email, :name, :topic))
          return id
        end

        case who
        when :them then HelpDesk.reply(@db, secret: secret(id), id: key, body:)
        else HelpDesk.answer(@db, token:, request_id: id, id: key, body:, internal: who == :note)
        end
        key
      end

      # The mailer may have been quicker; then only the date is missing.
      def deliver(message_id, moment)
        keys = %w[help_received help_reply].map { "#{it}/#{message_id}" }
        @admin[EMAILS].where(dedupe_key: keys).each do |row|
          sent_at = moment + 5
          if row[:secrets]
            data = row[:data].is_a?(String) ? JSON.parse(row[:data]) : row[:data].to_h
            data = data.merge(Mailer::Vault.open(row[:secrets].to_s, context: row[:dedupe_key]))
            message = Mailer.render(row[:template], data, id: row[:id], to: row[:recipient])
            Mailer::DemoInbox.deliver(@admin, message)
          end
          @admin[Mailer::DemoInbox::TABLE].where(id: row[:id]).update(sent_at:)
          @admin[EMAILS].where(id: row[:id]).update(status: "SENT", provider: "inbox", secrets: nil, created_at: moment, sent_at:)
        end
      end

      def secret(id)
        Shared::FieldCipher.default.decrypt(@admin[HelpDesk::REQUESTS].where(id:).get(:secret), context: "requests.secret:#{id}")
      end

      def token = @token ||= Operators.open_session(@db, operator_id: Door.operator_id(@db), via: "demo").fetch("token")
    end
  end
end
