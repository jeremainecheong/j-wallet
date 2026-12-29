# frozen_string_literal: true

module Jwallet
  module Demo
    # What the status page remembers of the last three months: mostly nothing,
    # a few bad mornings and what was said about them. Nobody took part in
    # these, so they are written down after the story instead of played.
    class StatusHistory
      DAYS = 90
      DAY = 86_400
      # when: [days before the end, hour of the day in UTC]. says: [minutes in, stage, words].
      PAST = [
        { when: [71, 9], minutes: 38, level: "DEGRADED", parts: %w[emails], title: "Receipts were arriving late", says: [
          [2, "INVESTIGATING", "Receipts and sign-in codes are taking up to ten minutes to arrive. Payments are not affected."],
          [17, "MONITORING", "Emails are going out again and the ones that waited are on their way."],
          [38, "RESOLVED", "Every waiting email has been delivered. Nothing was lost."]
        ] },
        { when: [46, 13], minutes: 24, level: "OUTAGE", parts: %w[payments topups], title: "Card payments were not going through",
          says: [
            [3, "INVESTIGATING", "Paying by card and adding money from a card are failing. Paying from a balance works."],
            [11, "IDENTIFIED",
             "The company that handles our card payments has a problem. Nobody is charged for a payment that failed."],
            [19, "MONITORING", "Cards are working again. We are watching closely."],
            [24, "RESOLVED",
             "Card payments have been normal for a while. If a payment shows as pending, it settles by itself within the hour."]
          ] },
        { when: [19, 6], minutes: 95, level: "DEGRADED", parts: %w[payouts], title: "Morning payouts went out late", says: [
          [10, "INVESTIGATING", "This morning's payouts have not all left yet. Your balance is right and nothing is missing."],
          [95, "RESOLVED", "All of today's payouts are on their way and will arrive on their usual day."]
        ] },
        { when: [8, 16], minutes: 7, level: "DEGRADED", parts: %w[developers], title: "Webhooks are late",
          automatic: true, says: [
            [0, "INVESTIGATING", StatusPage::AutomaticIncident::OPENED], [7, "RESOLVED", StatusPage::AutomaticIncident::OVER]
          ] }
      ].freeze
      WORK = { days: 3, hour: 2, hours: 1, parts: %w[payouts], title: "Work on payouts",
               body: "Instant payouts will pause for up to an hour. Regular payouts and payments go on as usual." }.freeze

      def initialize(db, ends_at:)
        @db = db
        @ends_at = Time.at(ends_at).utc
      end

      def write
        Jwallet::Shared::Db.transaction(@db) do
          PAST.each { tell(it) }
          plan
          @db[StatusPage::DAYS].insert_conflict.multi_insert(days)
        end
      end

      # A row for each part and day. Today counts until now.
      def days
        (0...DAYS).flat_map do |ago|
          start = midnight - (ago * DAY)
          whole = ago.zero? ? (@ends_at - midnight).to_i : DAY
          StatusPage::COMPONENTS.map { |name| { component: name, day: start.to_date, **split(whole, name, start) } }
        end
      end

      private

      def midnight = Time.utc(@ends_at.year, @ends_at.month, @ends_at.day)
      def start_of(incident) = midnight - (incident[:when].first * DAY) + (incident[:when].last * 3600)

      def split(whole, name, day)
        trouble = PAST.select { it[:parts].include?(name) && start_of(it).to_date == day.to_date }
        degraded, outage = %w[DEGRADED OUTAGE].map { |level| trouble.select { it[:level] == level }.sum { it[:minutes] * 60 } }
        { operational_secs: whole - degraded - outage, degraded_secs: degraded, outage_secs: outage }
      end

      def tell(incident)
        id = SecureRandom.uuid
        from = start_of(incident)
        automatic = incident.fetch(:automatic, false)
        @db[StatusPage::INCIDENTS].insert(id:, kind: "INCIDENT", stage: "RESOLVED", automatic:, starts_at: from, created_at: from,
                                          resolved_at: from + (incident[:minutes] * 60), created_by: automatic ? nil : nadia,
                                          components: parts(incident), **incident.slice(:title, :level))
        incident[:says].each { |minute, stage, body| say(id, stage, body, from + (minute * 60), automatic ? nil : nadia) }
      end

      def plan
        id = SecureRandom.uuid
        from = midnight + (WORK[:days] * DAY) + (WORK[:hour] * 3600)
        said = @ends_at - (20 * 3600)
        @db[StatusPage::INCIDENTS].insert(id:, kind: "MAINTENANCE", stage: "SCHEDULED", level: "OPERATIONAL", title: WORK[:title],
                                          components: parts(WORK), created_by: nadia, created_at: said,
                                          starts_at: from, ends_at: from + (WORK[:hours] * 3600))
        say(id, "SCHEDULED", WORK[:body], said, nadia)
      end

      def say(incident_id, stage, body, created_at, operator_id)
        @db[StatusPage::UPDATES].insert(id: SecureRandom.uuid, incident_id:, stage:, body:, created_at:, operator_id:)
      end

      def parts(plan) = Sequel.lit("?::STRING[]", "{#{plan[:parts].join(',')}}")
      def nadia = @nadia ||= Door.operator_id(@db)
    end
  end
end
