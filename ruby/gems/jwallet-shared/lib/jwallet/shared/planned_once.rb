# frozen_string_literal: true

require "pg"
require "sequel"

module Jwallet
  module Shared
    # Extends a connection so that the database plans a query once and not each
    # time somebody asks it about another order. Sequel writes the values into
    # the SQL, so to the database every query is a new one, and planning was a
    # third of the time it spent on the pages of the app.
    #
    # Ids, times and JSON are taken out of the SQL and sent beside it. From the
    # second time a connection sees what is left, it is a prepared statement.
    # Words such as a status stay where they are: they say which index to use.
    # So do numbers, so a statement that says how long a request took, or that
    # writes any number of rows, is a new one almost every time. Only its first
    # few are kept: each takes some 17 kB of the database's memory in every
    # connection, and six webhook senders once filled all of it that way.
    #
    # Bulk has its own way (Remembered), because it sends several at once.
    module PlannedOnce
      # Statements a connection keeps, the ones used last.
      MOST = 200
      # Texts we remember having seen, over all connections.
      MOST_SEEN = 5_000
      # Statements worth keeping that are the same but for their values and how many rows they write.
      MOST_ALIKE = 8
      VALUE = /'[^']*+(?:''[^']*+)*+'|\$?\b\d+(?:\.\d+)?\b/
      SEVERAL = /(\?|\([^()]*\))(?:, \1)+/
      READS_OR_WRITES = /\A\s*\(?\s*(?:SELECT|WITH|INSERT|UPDATE|DELETE)\b/i
      # A plain string, with its value in the first group. Comments, names in
      # quotes and strings with a letter in front come before it, so that a
      # quote inside one of them is not taken for the start of a string.
      STRING = %r{--[^\n]*|/\*.*?\*/|"[^"]*"|\b[eE]'(?:[^'\\]|\\.|'')*'|\b[A-Za-z]'[^']*'|'([^']*+(?:''[^']*+)*+)'}m
      VARIES = /\h{8}-\h{4}-\h{4}-\h{4}-\h{12}|\A\d{4}-\d\d-\d\d[ T]\d\d:|\A\{.*\}\z/m
      # A table got a new column, say. The database will not run what it planned before that.
      OUTDATED = /cached plan must not change result type/

      @seen = {}
      @alike = Hash.new { |all, shape| all[shape] = Set.new }
      @lock = Mutex.new

      class << self
        # [the SQL without its values, the values], or nil when there is nothing to gain.
        def take_apart(sql)
          return unless READS_OR_WRITES.match?(sql)

          values = []
          text = sql.gsub(STRING) do |whole|
            value = Regexp.last_match(1)
            next whole unless value && VARIES.match?(value)

            values << value.gsub("''", "'")
            "$#{values.size}"
          end
          [text, values] if values.any?
        end

        # Is this worth keeping? Not the first time, because many queries are asked only once.
        def again?(text)
          @lock.synchronize do
            [@seen, @alike].each { it.clear if it.size > MOST_SEEN }
            before = @seen.fetch(text, false)
            @seen[text] = true if before == false
            next false unless before == true
            next true if among_the_first?(text)

            @seen[text] = :enough
            false
          end
        end

        def among_the_first?(text)
          alike = @alike[text.gsub(VALUE, "?").gsub(SEVERAL, "\\1").gsub(SEVERAL, "\\1")]
          alike.include?(text) || (alike.size < MOST_ALIKE && !alike.add(text).nil?)
        end

        # The database could not tell what type a value is without seeing it. Such a query is sent as it always was.
        def unfit!(text) = @lock.synchronize { @seen[text] = :unfit }
      end

      private

      # Sequel's Adapter calls this for every statement.
      def execute_query(sql, args)
        text, values = PlannedOnce.take_apart(sql) unless args
        return super unless text && (name = planned(text))

        begin
          @db.log_connection_yield(sql, self) { exec_prepared(name, values) }
        rescue PG::Error => e
          raise unless OUTDATED.match?(e.message)

          forget(text)
          rerun_transaction(e)
          super
        end
      end

      def planned(text)
        @planned ||= {}
        name = @planned.delete(text)
        return @planned[text] = name if name
        return unless PlannedOnce.again?(text)

        forget(@planned.first.first) while @planned.size >= MOST
        name = "once_#{@planned_so_far = @planned_so_far.to_i + 1}"
        prepare(name, text)
        @planned[text] = name
      rescue PG::ConnectionBad
        raise
      rescue PG::Error => e
        PlannedOnce.unfit!(text)
        rerun_transaction(e)
        nil
      end

      def forget(text)
        name = @planned.delete(text)
        exec("DEALLOCATE #{name}") if name && transaction_status != PG::PQTRANS_INERROR
      end

      # The error ended the transaction. Db.transaction runs it again, and does not come here a second time.
      def rerun_transaction(error)
        raise Sequel::SerializationFailure, error.message if transaction_status == PG::PQTRANS_INERROR
      end
    end
  end
end
