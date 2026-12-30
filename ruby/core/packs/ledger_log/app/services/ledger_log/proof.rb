# frozen_string_literal: true

module LedgerLog
  # Everything a device needs to check, by itself, that a journal is in the log:
  # the parts it may see, hashes in place of the others, the path up to the
  # root, and the signed checkpoint with that root.
  class Proof
    Shown = Data.define(:text, :salt, :digest)
    Sealed = Data.define(:journal_id, :parts, :index, :size, :path)

    # The proofs, and the Head they lead to. [nil, []] when nothing is sealed.
    def self.for(db, journal_ids, &)
      head = LedgerLog.head(db) or return [nil, []]
      tree = Merkle.new(HashStore.new(db, head.log_id))
      entries = db[ENTRIES].where(journal_id: journal_ids, log_id: head.log_id).where { idx < head.size }.as_hash(:journal_id)
      written = Journals.read(db, entries.keys).to_h { |journal, postings| [journal[:id], [journal, postings]] }
      proofs = journal_ids.uniq.filter_map do |id|
        entry = entries[id] or next
        new(entry, *written.fetch(id), tree, head).call(&)
      end
      [head, proofs]
    end

    def initialize(entry, journal, postings, tree, head)
      @entry = entry
      @written = Entry.new(journal, postings, entry[:salt])
      @tree = tree
      @head = head
    end

    def call
      header, *postings = @written.parts
      shown = [show(header)] + postings.zip(@written.postings).map { |part, row| yield(row) ? show(part) : hide(part) }
      Sealed.new(journal_id: @entry[:journal_id], parts: shown, index: @entry[:idx], size: @head.size,
                 path: @tree.inclusion(@entry[:idx], @head.size))
    end

    private

    def show(part) = Shown.new(text: part.text, salt: part.salt, digest: nil)
    def hide(part) = Shown.new(text: nil, salt: nil, digest: part.hash_value)
  end
end
