# frozen_string_literal: true

require "openssl"

module Jwallet
  module Shared
    # Finds people by name while names stay encrypted. Beside each encrypted
    # name the row keeps one token per word: a keyed hash that says whether two
    # words are the same and nothing else. Without JWALLET_FIELD_KEYS, a
    # database dump does not say which word a token stands for.
    #
    # Only whole words match. Tokens for the first letters of a name would make
    # typing easier, but how often each one occurs would give the names away.
    #
    # Tokens are made with the newest field key and looked up under every
    # listed one, so search keeps working while a key is being replaced.
    class NameIndex
      LABEL = "jwallet name index v1"
      TOKEN_CHARS = 32

      def self.default = new(FieldCipher.default)

      # "Zoë O'Brien-Tan" is three words: zoe, obrien, tan.
      def self.words(text)
        folded = text.to_s.unicode_normalize(:nfkd).gsub(/\p{Mn}|['’]/, "").downcase
        folded.scan(/[[:alnum:]]+/).uniq
      end

      def initialize(cipher)
        @keys = cipher.derive(LABEL)
      end

      # What to store for a name, given in any number of parts.
      def tokens(*names)
        id, key = @keys.first
        self.class.words(names.join(" ")).map { |word| token(id, key, word) }.sort
      end

      # The same as a value for a STRING[] column. Tokens hold no spaces.
      def column(*names) = Sequel.lit("string_to_array(?, ' ')", tokens(*names).join(" "))

      # Whether stored tokens were made with the newest key.
      def current?(tokens) = !tokens.nil? && tokens.all? { it.start_with?("#{@keys.first.first}.") }

      # One list for each listed key. A row matches when it holds every token
      # of any one list.
      def lookups(text)
        words = self.class.words(text)
        return [] if words.empty?

        @keys.map { |id, key| words.map { |word| token(id, key, word) } }
      end

      private

      def token(id, key, word) = "#{id}.#{OpenSSL::HMAC.hexdigest('SHA256', key, word)[0, TOKEN_CHARS]}"
    end
  end
end
