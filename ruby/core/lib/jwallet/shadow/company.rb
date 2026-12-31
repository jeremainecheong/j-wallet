# frozen_string_literal: true

module Jwallet
  module Shadow
    # Who belongs together. A refund names an order and nobody else, but it
    # changes the wallet that paid and the shop that was paid. Calls that
    # changed something and named the order with them say so.
    class Company
      # An order knows its shop, its payer and a few more. A shop or a wallet soon knows more than this, and does not
      # need to: whatever changes one names it, or names an order that knows it.
      FEW = 20

      def initialize
        @of = Hash.new { |all, name| all[name] = Set.new }
        @made = Set.new
        @person = {}
      end

      # A payment names the wallet and a subscription its owner, and both take from the same money.
      def owns(owner, wallet) = @person[wallet] = owner

      # Everything a call concerns. Empty for one that may concern somebody nobody named: a job over everybody, or a
      # change to something (about) from before the tape, whose people are anyone's guess. A read that came too early
      # or too late is simply asked again, so for a read its own names are enough.
      def of(asked, told, reads:, about: [])
        asked, told = [asked, told].map { |names| names.map { @person.fetch(it, it) } }
        words = asked | told
        return words if reads

        unknown = asked.empty? || about.any? { !@made.include?(it) || many?(it) }
        @made.merge(told - asked)
        words.each { |word| @of[word].merge(words - [word]) if @of[word].size <= FEW }
        return [] if unknown

        words | words.reject { many?(it) }.flat_map { @of[it].to_a }
      end

      private

      def many?(name) = @of.key?(name) && @of[name].size > FEW
    end
  end
end
