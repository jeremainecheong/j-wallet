# frozen_string_literal: true

require_relative "company"
require_relative "comparison"
require_relative "order"
require_relative "side"
require_relative "speed"

module Jwallet
  module Shadow
    # Asks both versions everything the running core was asked, each on its own
    # copy of the database, and compares the two answers.
    #
    # The new version is not compared with what the customer got but with the
    # running version, asked the same again. Both copies miss the same things
    # that only happened for real and take part in the same races, so whatever
    # is left between them comes from the code. How often the running version
    # gave its customer's answer again (faithful) says how real the trial was.
    class Trial
      READS = /\A(Get|List|Find|Preview|Explain|Authenticate)[A-Z]/
      # Opening a wallet that is there says what it holds, so it may be asked again like a read.
      ASK_AGAIN = /#{READS}|\AOpenWallet\z/
      # Fields for something that somebody paid for, or will.
      PAID_FOR = %w[id order_id payment_id subscription_id].freeze
      # One call and what came of it. again: a read that only agreed when nothing else was running.
      Result = Data.define(:rpc, :reads, :old_ms, :new_ms, :differences, :faithful, :again, :code)

      attr_reader :skipped, :results, :between, :timed_again

      # So many reads of each kind are kept, to be timed again.
      SAMPLES = 40

      def initialize(old:, new:, workers: 8)
        @old = old
        @new = new
        @between = Names.new
        @used_before = Set.new
        @lock = Mutex.new
        @results = []
        @skipped = Hash.new(0)
        @samples = Hash.new { |all, rpc| all[rpc] = [] }
        @timed_again = {}
        @order = Order.new(workers:)
        @company = Company.new
      end

      def add(entry)
        reads = READS.match?(entry.rpc)
        rpc = "#{entry.service.split('.').last}/#{entry.rpc}"
        live = live_answer(entry) or return skip(rpc, "the running core was too busy to answer")
        request = decode(entry, :input, entry.request) or return skip(rpc, "the new version has no such call")
        keys = concerned(request, live, reads:)
        # A job over everything that stops after a while gets as far as the machine lets it. Here it goes to the end.
        request.max_seconds = 0 if job?(request)
        @order.add(keys:, reads:) { try(entry, request, live, rpc:, reads:) }
      end

      # wallets: {wallet => owner}, those from before the tape.
      def know(wallets) = wallets.each { |wallet, owner| @company.owns(owner, wallet) }

      def finish
        @order.finish
        raise @order.broken if @order.broken

        self
      end

      # Reads that look slower are asked again once everything else is over, one side after the other. Beside a trial
      # one copy may just have had the busier database.
      def time_again
        Speed.new(@results).slower.map { it[:call] }.each do |rpc|
          next if @samples[rpc].size < Speed::SLOWER[:calls]

          @timed_again[rpc] = @samples[rpc].each_with_index.map do |(entry, request), i|
            asked = [@old, @new].rotate(i % 2).to_h { |side| [side, side.ask(entry, request).ms] }
            asked.values_at(@old, @new)
          end
        end
        self
      end

      def waiting = @order.waiting
      def left_out = @order.left_out
      def differing = @lock.synchronize { @results.count { it.differences.any? } }

      private

      # Who or what a call is about, for the order that calls have to keep. Empty for everything.
      def concerned(request, live, reads:)
        asked, told = [Tree.of(request), live.tree].map { words_in(it) }
        @used_before.merge(asked).merge(told)
        return [] if job?(request)

        if live.tree && request.is_a?(Jwallet::Core::V1::OpenWalletRequest)
          @company.owns(request.owner_id, live.tree["wallet_id"])
        end
        # A key belongs to one request and says nothing about who else is in it.
        asked -= [request.idempotency&.key] if !reads && request.respond_to?(:idempotency)
        about = PAID_FOR.filter_map { |field| request[field] if request.respond_to?(field) }.reject(&:empty?)
        @company.of(asked, told, reads:, about:)
      end

      def job?(request) = request.respond_to?(:max_seconds)

      def skip(rpc, why) = @lock.synchronize { @skipped["#{rpc}: #{why}"] += 1 }

      def try(entry, request, live, rpc:, reads:, again: false)
        old, new = ask_both(entry, request)
        sample(rpc, entry, request) if reads
        faithful = meet(live, old, new)
        differences = Comparison.new(@between, used_before: @used_before).call(old.comparable, new.comparable)
        # Something that shares no name with it may have changed what it reads, between the one answer and the other.
        if differences.any? && ASK_AGAIN.match?(entry.rpc) && !again
          return @order.alone { try(entry, request, live, rpc:, reads:, again: true) }
        end

        keep(Result.new(rpc:, reads:, old_ms: old.ms, new_ms: new.ms, differences:, faithful:, again:, code: old.code))
      end

      def sample(rpc, entry, request)
        @lock.synchronize { @samples[rpc].push([entry, request]).shift(@samples[rpc].size > SAMPLES ? 1 : 0) }
      end

      # At the same moment, so that neither has the quieter machine.
      def ask_both(entry, request)
        old = Thread.new { @old.ask(entry, request) }
        new = @new.ask(entry, request)
        [old.value, new]
      end

      # Learns what each copy calls the things in this answer.
      def meet(live, old, new)
        Comparison.new(@new.names, times: false).call(live.comparable, new.comparable)
        Comparison.new(@old.names, times: false).call(live.comparable, old.comparable).empty?
      end

      def keep(result) = @lock.synchronize { @results << result }

      # nil for an answer that says nothing about the version, such as "try again".
      def live_answer(entry)
        return Answer.said(decode(entry, :output, entry.response) || return) unless entry.refusal

        refusal = Answer.refused(entry.refusal.code, entry.refusal.error_code, entry.refusal.message)
        refusal unless refusal.passing? || refusal.code == GRPC::Core::StatusCodes::CANCELLED
      end

      def decode(entry, side, bytes)
        service = Shadow.service(entry.service) or return
        call = service::Service.rpc_descs[entry.rpc.to_sym] or return
        call.public_send(side).decode(bytes)
      end

      # Ids, tokens and addresses: what the call is about.
      def words_in(tree)
        Tree.texts(tree).flat_map { |text| text.match?(/\A\S+@\S+\z/) ? [text] : Names.in(text) }.uniq
      end
    end
  end
end
