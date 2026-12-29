# frozen_string_literal: true

module Risk
  # The rules staff wrote. Read at most every few seconds; when they cannot be
  # read, the last ones known still apply.
  module CustomRules
    TABLE = Sequel[:risk][:rules]
    REFRESH = 5
    OPERATORS = { "at_least" => :>=, "at_most" => :<=, "is" => :== }.freeze

    Rule = Data.define(:id, :name, :operation, :conditions, :action) do
      def self.from(row)
        conditions = row[:conditions]
        new(**row.slice(:id, :name, :operation, :action),
conditions: conditions.is_a?(String) ? JSON.parse(conditions) : conditions.to_a)
      end

      # All conditions hold. A fact that is not known holds for none.
      def fires?(signals)
        conditions.all? do |condition|
          value = signals[condition["signal"]]
          !value.nil? && value.public_send(OPERATORS.fetch(condition["op"]), condition["value"])
        end
      end
    end

    @lock = Mutex.new
    @rules = []
    @read_at = nil

    class << self
      def current
        return @rules if @read_at && now - @read_at < REFRESH

        # One thread reads; the others go on with what is there.
        if @lock.try_lock
          begin
            @rules = read
            @read_at = now
          ensure
            @lock.unlock
          end
        end
        @rules
      end

      def forget! = @read_at = nil

      private

      def read = Db.connection[TABLE].where(removed_at: nil).order(:created_at).map { Rule.from(it) }
      def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end
  end
end
