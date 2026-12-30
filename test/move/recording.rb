# frozen_string_literal: true

require "json"
require "time"

# What happened in a run and when, for the page that plays it back (web/lib/demo/moveRecording.json). Times are
# milliseconds since the first customer.
class Recording
  EVENTS = %w[import.started import.done compare.same].freeze

  # events: the mover's log lines, as hashes. switches: rows of placement.switches, oldest first.
  def initialize(calls:, switches:, events:, busy:, begun:)
    @calls = calls
    @switches = switches
    @events = events
    @busy = busy
    @begun = begun
  end

  def to_h
    { recorded: @begun.utc.strftime("%F"), lasts: @calls.map { ms(it.at) + (it.seconds * 1000).round }.max,
      requests: @calls.size, failed: @calls.count { it.answer != "ok" || it.repeats.any? },
      copy: copy, switches: @switches.map { switch(it) }, payments: }
  end

  private

  # [when it was asked for, how long the answer took, 1 for the shop that moves and 0 for the one next door]
  def payments
    @calls.select { it.kind == :pay }.sort_by(&:at).map { [ms(it.at), (it.seconds * 1000).round, it.shop == @busy ? 1 : 0] }
  end

  def copy
    started, done, same = EVENTS.map { |name| @events.find { it["event"] == name } }
    { from: ms(moment(started)), to: ms(moment(done)), rows: done["rows"], compared: ms(moment(same)) }
  end

  # The row is written once the shop is open again.
  def switch(row)
    { to: row[:to_cluster], closed: ms(row[:created_at]) - row[:closed_ms], for: row[:closed_ms],
      steps: JSON.parse(row[:detail])["steps"].transform_values(&:round) }
  end

  def moment(event) = Time.parse(event.fetch("time"))
  def ms(time) = ((time - @begun) * 1000).round
end
