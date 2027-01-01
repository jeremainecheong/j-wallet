# frozen_string_literal: true

module Jwallet
  module Demo
    # The log of sealed journals (docs/architecture/0023) starts over with the world. What it held goes,
    # but the names of ended logs stay for as long as somebody may come back who remembers one: /books
    # takes a record that vanished without a reason for tampering, as it should.
    class SealedRecord
      REASON = "The demo started over with new made-up sales."
      REMEMBERED = 60 # a month: every night ends two, one of them the unfinished world's
      # An ended log keeps its name only. The sealing process fills the new one.
      CONTENTS = %w[entries nodes publications checkpoints progress].map { "ledger_log.#{it}" }.freeze

      def initialize(db:, admin:)
        @db = db
        @admin = admin
      end

      def start_over
        return unless LedgerLog.keeps_log?

        @admin.run("TRUNCATE #{CONTENTS.join(', ')}")
        log = LedgerLog.start_over(@db, reason: REASON)
        @admin[LedgerLog::LOGS].where { id < log[:id] - REMEMBERED }.delete
      end
    end
  end
end
