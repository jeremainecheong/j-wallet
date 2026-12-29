# frozen_string_literal: true

module StatusPage
  # The incident the checks keep by themselves: one at a time, holding every
  # part in trouble that no person has written about yet.
  class AutomaticIncident
    TITLES = {
      "payments" => ["Payments are slow", "Payments are not going through"],
      "wallets" => ["Wallets are slow", "Wallets are not available"],
      "topups" => ["Adding money is slow", "Adding money is not working"],
      "payouts" => ["Payouts are late", "Payouts are not going out"],
      "dashboard" => ["The dashboard and till are slow", "The dashboard and till are not available"],
      "developers" => ["Webhooks are late", "The API is not available"],
      "emails" => ["Emails are late", "Emails are not going out"]
    }.freeze
    SEVERAL = ["Parts of jwallet are slow", "Parts of jwallet are not available"].freeze
    OPENED = "Our checks noticed this and our team has been told. We will write here as soon as we know more."
    CHANGED = "More has changed since we last wrote. This now covers what is listed here."
    WORK_OVER = "The time we set aside for this work is over."
    OVER = "Every check has been fine for the last few minutes, so we are closing this."

    def initialize(db) = @db = db

    # Planned work ends when we said it would, unless staff closed it before.
    def end_planned_work
      @db[INCIDENTS].where(kind: "MAINTENANCE", resolved_at: nil).where { ends_at <= Sequel.function(:now) }
                    .returning(:id).update(stage: "COMPLETED", resolved_at: Sequel::CURRENT_TIMESTAMP)
                    .each { say(it[:id], "COMPLETED", WORK_OVER) }
    end

    # levels: {"payments" => "DEGRADED"}, what the page shows now.
    def follow(levels)
      running = @db[INCIDENTS].where(resolved_at: nil).where { starts_at <= Sequel.function(:now) }.for_update.all
      own = running.find { it[:automatic] }
      covered = (running - [own]).flat_map { parts(it) }
      troubled = levels.reject { |name, level| level == "OPERATIONAL" || covered.include?(name) }
      if own.nil? then start(troubled) if troubled.any?
      elsif troubled.empty? then close(own)
      else change(own, troubled)
      end
    end

    private

    def start(troubled)
      id = SecureRandom.uuid
      @db[INCIDENTS].insert(id:, kind: "INCIDENT", automatic: true, stage: "INVESTIGATING", **describe(troubled))
      say(id, "INVESTIGATING", OPENED)
    end

    # Written about again only when it gets worse or wider, not for every wobble.
    def change(own, troubled)
      described = describe(troubled)
      worse = LEVELS.index(described[:level]) > LEVELS.index(own[:level])
      wider = (troubled.keys - parts(own)).any?
      return unless worse || wider

      @db[INCIDENTS].where(id: own[:id]).update(**described)
      say(own[:id], own[:stage], CHANGED)
    end

    def close(own)
      @db[INCIDENTS].where(id: own[:id]).update(stage: "RESOLVED", resolved_at: Sequel::CURRENT_TIMESTAMP)
      say(own[:id], "RESOLVED", OVER)
    end

    def describe(troubled)
      level = troubled.values.max_by { LEVELS.index(it) }
      titles = troubled.one? ? TITLES.fetch(troubled.keys.first) : SEVERAL
      { title: titles[LEVELS.index(level) - 1], level:, components: Sequel.lit("?::STRING[]", "{#{troubled.keys.join(',')}}") }
    end

    def say(incident_id, stage, body) = @db[UPDATES].insert(id: SecureRandom.uuid, incident_id:, stage:, body:)
    def parts(row) = Reader.array(row[:components])
  end
end
