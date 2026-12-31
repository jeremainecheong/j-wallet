# frozen_string_literal: true

require_relative "events"
require_relative "outbox"

module Jwallet
  module Shared
    # Events written while they did not fit their schema (Outbox). Their money
    # has moved; only telling others about it waits. Sent on, one keeps its id
    # and its time, but events about the same thing may have passed it.
    module HeldEvents
      Held = Data.define(:event_id, :topic, :event_type, :schema_version, :created_at, :problems)
      BATCH = 500

      module_function

      # The oldest ones, with what is still wrong with each.
      def list(db, limit: BATCH) = waiting(db).limit(limit).all.map { describe(it) }

      # Publishes all that fit by now. Returns [sent on, still held].
      def release(db)
        sent = kept = 0
        after = nil
        loop do
          rows = later(waiting(db), after).limit(BATCH).all
          break if rows.empty?

          fit, misfits = rows.map { describe(it) }.partition { it.problems.empty? }
          sent += publish(db, fit)
          kept += misfits.size
          after = rows.last.values_at(:created_at, :event_id)
        end
        [sent, kept]
      end

      def publish(db, held)
        held.group_by(&:topic).sum do |topic, events|
          db[Outbox::TABLE].where(event_id: events.map(&:event_id), topic: "#{Outbox::HELD}#{topic}").update(topic:)
        end
      end

      # In the words of the partial index outbox_held.
      def waiting(db) = db[Outbox::TABLE].where(Sequel.lit("topic LIKE 'held:%'")).order(:created_at, :event_id)

      def later(rows, after) = after ? rows.where(Sequel.lit("(created_at, event_id) > (?, ?)", *after)) : rows

      def describe(row)
        topic = row[:topic].delete_prefix(Outbox::HELD)
        about = row.slice(:event_type, :schema_version)
        Held.new(event_id: row[:event_id], topic:, **about, created_at: row[:created_at],
                 problems: Events.problems(topic:, **about, value: JSON.parse(row[:payload].to_s)))
      end
      private_class_method :publish, :waiting, :later, :describe
    end
  end
end
