# frozen_string_literal: true

module Jwallet
  module Shadow
    # Two copies of jwallet give the same new order two different ids, because
    # ids are random. This remembers which id here is which id there, one to
    # one, so that "order 3f2 was paid" and "order a91 was paid" are the same
    # answer as long as 3f2 and a91 are the same order everywhere.
    class Names
      TOKEN = /[A-Za-z0-9][A-Za-z0-9_-]{4,}[A-Za-z0-9]/
      UUID = /\A\h{8}-\h{4}-\h{4}-\h{4}-\h{12}\z/

      class << self
        # Whether a word was drawn at random, like an id, a session token or a hash, and not chosen by somebody.
        def random?(word)
          return true if UUID.match?(word)

          word.length >= 16 && word.match?(/\d/) && word.match?(/[A-Za-z]/) && word.each_char.uniq.size >= 8
        end

        # "sk_test_1a2b" and "sk_test_9z8y", but not "sk_test_1a2b" and "pk_test_9z8y".
        def alike?(one, other)
          one.length == other.length && one[/\A.*_/] == other[/\A.*_/] && random?(one) && random?(other) &&
            UUID.match?(one) == UUID.match?(other)
        end

        def in(text) = text.scan(TOKEN).select { random?(it) }
      end

      def initialize
        @there = {}
        @here = {}
        @lock = Monitor.new
      end

      # Whether the two may be the same thing, given all that was seen before. From then on they are.
      def same!(here, there)
        @lock.synchronize do
          next @there[here] == there if @there.key?(here) || @here.key?(there)

          @here[there] = here
          @there[here] = there
          true
        end
      end

      # For a short code, which may be drawn again for something else.
      def lately!(here, there)
        @lock.synchronize { @there[here] = there if here.length >= 6 }
        true
      end

      def known?(here, there) = @lock.synchronize { @there[here] == there }

      # A text as the other side would write it.
      def translate(text)
        @lock.synchronize { @there[text] || text.gsub(TOKEN) { @there.fetch(it, it) } }
      end
    end
  end
end
