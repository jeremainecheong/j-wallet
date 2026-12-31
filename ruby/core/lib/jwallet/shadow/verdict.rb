# frozen_string_literal: true

require "json"
require "yaml"
require_relative "speed"

module Jwallet
  module Shadow
    # What a trial says about the new version: ready, or why not.
    class Verdict
      # A difference somebody wants, from expected.yml: the call and field it is in, and why.
      Expected = Struct.new(:call, :field, :reason, :used) do
        def covers?(rpc, difference) = File.fnmatch(call, rpc) && File.fnmatch(field, difference.field)
      end

      LEAST = { answers: 300, writes: 30, calls: 10, faithful: 50 }.freeze
      def self.expected(path)
        list = path && File.exist?(path) ? YAML.safe_load_file(path) : nil
        (list || []).map { Expected.new(*it.fetch_values("call", "field", "reason"), 0) }
      end

      def initialize(trial, books: [], balanced: true, torn: nil, expected: [], least: LEAST)
        @results = trial.results
        @skipped = trial.skipped
        @speed = Speed.new(@results, again: trial.timed_again)
        @balanced = balanced
        @torn = torn
        @expected = expected
        @least = least
        @wrong = @results.flat_map { |result| unexpected(result.rpc, result.differences).map { [result.rpc, it] } }
        @books = unexpected("books", books)
      end

      # :ready, :different or :unknown. Unknown never lets a version through either.
      def outcome
        return :different if @wrong.any? || @books.any? || !@balanced || slower.any?

        @torn || too_little ? :unknown : :ready
      end

      def to_h
        { outcome:, **counts, differences: grouped, books: @books.map { |one| one.to_h.transform_values(&:to_s) },
          balanced: @balanced, slower:, speed: @speed.overall, skipped: @skipped, expected: @expected.map(&:to_h), torn: @torn,
          too_little:, by_call: }
      end

      def to_s
        meant = @expected.map { |one| "  expected: #{one.call} #{one.field}, #{one.used} times. #{one.reason}" }
        [headline, "", *summary, *findings, *meant].join("\n")
      end

      private

      def summary
        now = @speed.overall
        ["#{@results.size} answers compared, #{writes.size} of them to calls that change something, #{kinds} kinds of call.",
         "The running version gave its customer's own answer again in #{share(@results.count(&:faithful))}% of them.",
         "Median time: #{now[:old]} ms before, #{now[:new]} ms now."]
      end

      def findings
        answers = grouped.map { |one| "  #{one[:times]} times #{one[:call]} #{one[:field]}: #{one[:old]} became #{one[:new]}" }
        books = @books.map { "  afterwards, #{it.field}: #{short(it.old)} became #{short(it.new)}" }
        slow = slower.map { |one| "  slower: #{one[:call]}, #{one[:old]} to #{one[:new]} ms at the median" }
        [*answers, *books, *slow, *("  the new version's books do not balance" unless @balanced)]
      end

      def headline
        case outcome
        when :ready then "READY. The new version gives the same answers."
        when :different then "NOT READY. The new version answers differently."
        else "NO VERDICT: #{@torn || too_little}."
        end
      end

      def counts
        { answers: @results.size, writes: writes.size, calls: kinds, refusals: @results.count { it.code.positive? },
          asked_again: @results.count(&:again), faithful_percent: share(@results.count(&:faithful)),
          different_answers: @results.count { unexpected(it.rpc, it.differences, count: false).any? } }
      end

      def unexpected(rpc, differences, count: true)
        differences.reject do |difference|
          rule = @expected.find { it.covers?(rpc, difference) }
          rule.used += 1 if rule && count
          rule
        end
      end

      def kinds = @kinds ||= @results.map(&:rpc).uniq.size
      def writes = @writes ||= @results.reject(&:reads)

      def too_little
        return "the running version itself answers differently on a copy, so the copy says little" if unfaithful?
        return if @results.size >= @least[:answers] && writes.size >= @least[:writes] && kinds >= @least[:calls]

        "only #{@results.size} answers, #{writes.size} of them to calls that change something, of #{kinds} kinds, and it takes " \
          "#{@least[:answers]}, #{@least[:writes]} and #{@least[:calls]}"
      end

      def unfaithful? = @results.size >= @least[:answers] && share(@results.count(&:faithful)) < @least[:faithful]

      def grouped
        groups = @wrong.group_by { |rpc, difference| [rpc, difference.field] }
        rows = groups.map do |(call, field), found|
          { call:, field:, times: found.size, old: short(found.first.last.old), new: short(found.first.last.new) }
        end
        rows.sort_by { -it[:times] }
      end

      # Enough to see what changed. Whole texts could be somebody's name or message.
      def short(value)
        return value.inspect[0, 200] if !value.is_a?(String) || value.length <= 24 || Names::UUID.match?(value)

        "\"#{value[0, 12]}...\" (#{value.length} characters)"
      end

      def by_call
        @by_call ||= @results.group_by(&:rpc).sort_by { |_, list| -list.size }.to_h do |call, list|
          [call, { times: list.size, faithful: list.count(&:faithful), **@speed.of(call) }]
        end
      end

      def slower = @speed.slower

      def share(count) = @results.empty? ? 0 : (100.0 * count / @results.size).floor(1)
    end
  end
end
