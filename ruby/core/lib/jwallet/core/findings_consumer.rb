# frozen_string_literal: true

require "jwallet/telemetry"

module Jwallet
  module Core
    # Takes what Flink found from Kafka to risk.findings, where checks and the
    # ops console read it. bin/fraud-findings runs it. An error of the database's is raised, and Karafka
    # tries the same messages again until it works.
    class FindingsConsumer < Karafka::BaseConsumer
      def consume
        findings = messages.filter_map { read(it) }
        news = Risk::Findings.keep(Core.db, findings)
        findings.group_by(&:pattern).each do |pattern, same|
          Telemetry::Metrics::RISK_FINDINGS.increment(by: same.size, labels: { pattern: })
        end
        Telemetry.logger.info(event: "risk.findings_kept", count: news) if news.positive?
      end

      private

      def read(message)
        Risk::Findings::Found.parse(message.raw_payload.to_s)
      rescue Risk::Findings::Unreadable => e
        Telemetry.logger.warn(event: "risk.finding_unreadable", offset: message.offset, error: e.message)
        nil
      end
    end
  end
end
