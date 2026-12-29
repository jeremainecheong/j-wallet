# frozen_string_literal: true

require "jwallet/mailer/notifications"

module Jwallet
  module Demo
    # Fills the demo inbox with the last few days' emails, dated when they
    # would have arrived. The mailer decides who hears about what; its dedupe
    # keys keep its event consumer from sending the same ones again. A running
    # sender may deliver some first: the rows are the same, only the dates are set here.
    class PostRoom
      SINCE = 6 * 24 * 60 * 60
      EMAILS = Mailer::Queue::TABLE
      INBOX = Mailer::DemoInbox::TABLE

      def initialize(admin)
        @admin = admin
      end

      # events: as Timeline.events hands them over.
      # A block writes more letters to the queue, dated by itself, given the time from which they matter.
      def call(events, ends_at:)
        [EMAILS, INBOX].each { |table| @admin[table].delete } # sign-in codes from the story, no use to anyone
        started = @admin.get(Sequel.lit("clock_timestamp()"))
        recent = events.select { |e| e["created_at"] > ends_at - SINCE }.sort_by { |e| e["created_at"] }
        recent.each { |event| write(event, started) }
        yield ends_at - SINCE if block_given?
        deliver(started)
        recent.size
      end

      private

      def write(event, started)
        moment = event["created_at"]
        return if Mailer::Notifications.new(@admin, clock: -> { moment }).call(event).zero?

        # Out of the running sender's reach: it gives up on old emails, and erases the codes in them.
        @admin[EMAILS].where { created_at > started }.update(created_at: moment, next_attempt_at: Sequel.lit("now() + '1 hour'"))
      rescue Sequel::NoMatchingRow
        nil # the event's transaction was rolled back
      end

      def deliver(started)
        @admin[EMAILS].where { created_at < started }.order(:created_at).each_slice(200) do |rows|
          # Those the running sender was faster with have lost their secrets, and are in the inbox as they should be.
          delivered, waiting = rows.partition { it[:status] == "SENT" }
          delivered.each { |row| @admin[INBOX].where(id: row[:id]).update(sent_at: arrival(row)) }
          sent = Sequel[:excluded][:sent_at]
          @admin[INBOX].insert_conflict(target: :id, update: { sent_at: sent }).multi_insert(waiting.map { |row| letter(row) })
          @admin[EMAILS].where(id: rows.map { it[:id] })
                        .update(status: "SENT", provider: "inbox", secrets: nil, sent_at: :created_at, last_error: nil)
        end
      end

      def letter(row)
        data = row[:data].is_a?(String) ? JSON.parse(row[:data]) : row[:data].to_h
        data = data.merge(Mailer::Vault.open(row[:secrets].to_s, context: row[:dedupe_key])) if row[:secrets]
        message = Mailer.render(row[:template], data, id: row[:id], to: row[:recipient])
        { id: row[:id], recipient: message.to, sender: message.from, subject: message.subject, preview: message.preview,
          html: message.html, text: message.text, sent_at: arrival(row) }
      end

      def arrival(row) = row[:created_at] + rand(3..20)
    end
  end
end
