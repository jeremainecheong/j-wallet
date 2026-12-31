# frozen_string_literal: true

require "json"
require "time"
require_relative "names"
require_relative "tree"

module Jwallet
  module Shadow
    # What differs between two answers to the same question, apart from what
    # has to: ids, codes and tokens are random, so they only have to stand for
    # the same thing every time (Names), and the two were asked a moment apart.
    #
    # used_before: words from the real traffic. An id from there existed before the
    # copies were made, so both sides must use that very one. Without this a
    # new version that answers with somebody else's order would look fine.
    class Comparison
      Difference = Data.define(:field, :old, :new)
      # The two are asked at the same time. The rest is for a busy machine.
      SECONDS_APART = 5
      TIME = /\A\d{4}-\d\d-\d\d[T ]\d\d:\d\d(:\d\d(\.\d+)?)?( ?UTC|Z|[+-]\d\d(:?\d\d)?)\z/
      # What core draws at random but is too short to look like it: where it stands and what it looks like. Error codes
      # and plan names are not among them, and must be the same.
      DRAWN = {
        /\.code\z/ => /\A([2-9a-z]{10,}|[0-9A-F]{6})\z/, # links, tills, gift cards and invoices; sign-in, customers
        /\.confirmation\z/ => /\A\d{4}\z/, # what a buyer shows at the counter
        /\.uses?(\[\])?\.number\z/ => /\A\d{4}\z/, # the same for a subscription
        /\.number\z/ => /\A[A-Z]\d\d\z/, # what a shop calls out for an order
        /\.cards(\[\])?\.last4\z/ => /\A[2-9a-z]{4}\z/, # the end of a gift card's code
        /\.reference\z/ => /\AH-[2-9A-Z]{6}\z/ # a question to the help desk
      }.freeze
      PLACES = /cursor\z/

      # times: false leaves moments out, for comparing with an answer given minutes ago.
      def initialize(names, used_before: Set.new, times: true)
        @names = names
        @used_before = used_before
        @times = times
      end

      def call(old, new, field = "")
        found = []
        compare(old, new, field, found)
        found
      end

      private

      def compare(old, new, field, found)
        case [old, new]
        in [Hash, Hash] then (old.keys | new.keys).each { compare(old[it], new[it], join(field, it), found) }
        in [Array, Array] then lists(old, new, field, found)
        in [Tree::Moment, Tree::Moment] then differ(old, new, field, found) unless near?(old.seconds, new.seconds)
        in [Tree::Blob, Tree::Blob] then differ(old, new, field, found) unless blobs?(old.hex, new.hex)
        in [String, String] then texts(old, new, field, found)
        else differ(old, new, field, found) unless old == new
        end
      end

      def lists(old, new, field, found)
        return differ("#{old.size} entries", "#{new.size} entries", "#{field}[]", found) unless old.size == new.size

        old.zip(new) { |one, other| compare(one, other, "#{field}[]", found) }
      end

      def texts(old, new, field, found)
        return if old == new && words_agree?(old, new)
        return differ(old, new, field, found) if old.empty? || new.empty?
        return (differ(old, new, field, found) unless near?(Time.parse(old).to_f, Time.parse(new).to_f)) if [old, new].all?(TIME)

        documents = [json(old), json(new)]
        return compare(*documents, field, found) if documents.all?
        return if random_by_name?(old, new, field) || words_agree?(old, new)

        differ(old, new, field, found)
      end

      # The same text around words that stand for the same things.
      def words_agree?(old, new)
        return false unless old == new || old.gsub(Names::TOKEN, "\0") == new.gsub(Names::TOKEN, "\0")

        old.scan(Names::TOKEN).zip(new.scan(Names::TOKEN)).all? { |one, other| word?(one, other) }
      end

      def word?(old, new)
        return true if @names.known?(old, new)
        return !Names.random?(old) || @names.same!(old, new) if old == new

        Names.alike?(old, new) && fresh?(old, new) && @names.same!(old, new)
      end

      def random_by_name?(old, new, field)
        return @names.same!(old, new) if PLACES.match?(field)

        return false unless old.length == new.length && drawn?(old, field) && drawn?(new, field) && fresh?(old, new)
        # The last four digits of a real card are nobody's draw.
        return false if [old, new].all?(/\A\d{4}\z/) && field.end_with?("last4")

        # Short ones come up twice before long, so they stand for the thing they were last drawn for.
        old.length < 8 ? @names.lately!(old, new) : @names.same!(old, new)
      end

      def drawn?(text, field) = DRAWN.any? { |place, shape| place.match?(field) && shape.match?(text) }

      def blobs?(old, new)
        old == new || (old.length == new.length && old.length >= 32 && fresh?(old, new) && @names.same!(old, new))
      end

      def fresh?(old, new) = !@used_before.include?(old) && !@used_before.include?(new)

      def near?(old, new) = !@times || (old - new).abs <= SECONDS_APART

      def json(text)
        JSON.parse(text) if text.start_with?("{", "[")
      rescue JSON::ParserError
        nil
      end

      def differ(old, new, field, found) = found << Difference.new(field:, old:, new:)
      def join(field, name) = field.empty? ? name.to_s : "#{field}.#{name}"
    end
  end
end
