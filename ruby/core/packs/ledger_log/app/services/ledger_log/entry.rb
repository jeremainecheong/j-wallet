# frozen_string_literal: true

module LedgerLog
  # What the log says about one journal.
  #
  # A journal is written out as text, one part for the journal and one for each
  # posting. Each part is hashed with a salt of its own, and the leaf is made
  # of those hashes. So one part can be shown to somebody, with its salt, and
  # the leaf checked, while the others stay hashes nobody can guess at: a
  # customer sees what they paid and not what the shop paid in fees.
  #
  # The text is a format other programs depend on: jwallet_recon and the web
  # app write and read it too, and all three are held to test/ledger_log/vectors.json.
  # Never change a line of it. Add a v2 instead.
  class Entry
    Part = Data.define(:text, :salt) do
      def hash_value = OpenSSL::Digest::SHA256.digest(salt + text)
    end
    JOURNAL = "jwallet-journal-v1"
    POSTING = "jwallet-posting-v1"

    attr_reader :journal, :postings, :salt

    # postings: rows with the account's owner_type, owner_id and purpose.
    def initialize(journal, postings, salt)
      raise ArgumentError, "a salt has 32 bytes" unless salt.bytesize == 32

      @journal = journal
      @postings = postings.sort_by { it[:id] }
      @salt = salt
    end

    def leaf = Merkle.leaf(parts.map(&:hash_value).join)

    # The journal first, then its postings in the order of their ids.
    def parts
      @parts ||= [journal_text, *postings.map { posting_text(it) }].each_with_index.map do |text, number|
        Part.new(text:, salt: OpenSSL::HMAC.digest("SHA256", salt, "part #{number}"))
      end
    end

    private

    def journal_text
      write(JOURNAL, journal[:id], journal[:kind], journal[:reference_type], journal[:reference_id],
            journal[:reverses_journal_id], micros(journal[:created_at]))
    end

    def posting_text(row)
      write(POSTING, row[:id], row[:ledger_account_id], row[:owner_type], row[:owner_id], row[:purpose],
            row[:amount], row[:currency])
    end

    def write(*fields)
      lines = fields.map { it.nil? ? "-" : it.to_s }
      raise ArgumentError, "a field of the log cannot have a line break" if lines.any? { it.include?("\n") }

      "#{lines.join("\n")}\n".b
    end

    def micros(time) = (time.to_i * 1_000_000) + time.usec
  end
end
