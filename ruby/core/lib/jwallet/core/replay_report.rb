# frozen_string_literal: true

module Jwallet
  module Core
    # Prints what Risk::Replay found (bin/risk-replay).
    class ReplayReport
      LINE = "%-52<name>s %10<all>s %10<held>s %10<stopped>s"

      def initialize(report)
        @honest, @disputed = report.scored.partition(&:honest?)
        @attacks = report.attacks
        @findings = report.findings
      end

      def to_s = [honest, disputed, rules, findings, attacks].compact.join("\n\n")

      private

      def honest
        rows = @honest.group_by { it.attempt.operation }.sort.map { |name, list| line(name.tr("_", " ").capitalize, list) }
        ["Honest customers and shops", format(LINE, name: "", all: "all", held: "kept back", stopped: "stopped"),
         *rows, line("Everything", @honest), people].join("\n")
      end

      def line(name, list)
        felt = list.count(&:felt?)
        format(LINE, name:, all: list.size, held: list.count(&:stopped?) - felt, stopped: "#{felt} (#{percent(felt, list.size)})")
      end

      def people
        everyone = @honest.filter_map { it.attempt.buyer_id }.uniq.size
        met = @honest.select(&:felt?).filter_map { it.attempt.buyer_id }.uniq.size
        "#{met} of #{everyone} customers were ever stopped (#{percent(met, everyone)})."
      end

      def disputed
        return if @disputed.empty?

        "Payments whose card owner later said it was not them: #{@disputed.size}. " \
          "Looked wrong at the time: #{@disputed.count(&:stopped?)}."
      end

      def rules
        fired = @honest.select(&:stopped?).flat_map { |s| s.verdict.reasons.map { it["rule"] } }.tally.sort_by { -_2 }
        return "No rule stopped anything honest." if fired.empty?

        ["What stopped or kept back the honest ones", *fired.map { |rule, times| "  #{rule.ljust(30)} #{times}" }].join("\n")
      end

      def findings
        return if @findings.empty?

        "Seen across honest payments, which it should not be: #{@findings.map(&:key).uniq.map(&:first).tally}."
      end

      def attacks
        return if @attacks.empty?

        rows = @attacks.map do |a|
          format(LINE, name: a.name, all: dollars(a.moved), held: dollars(a.lost), stopped: percent(a.moved - a.lost, a.moved))
        end
        ["Attacks we made up, #{@attacks.first.runs} of each",
         format(LINE, name: "", all: "tried", held: "lost", stopped: "prevented"), *rows].join("\n")
      end

      def dollars(amount) = "$#{(amount / 100).to_s.gsub(/(\d)(?=(\d{3})+$)/, '\1,')}"
      def percent(part, whole) = whole.zero? ? "-" : format("%.2f%%", 100.0 * part / whole)
    end
  end
end
