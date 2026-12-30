# frozen_string_literal: true

# Writes vectors.json: one example of everything about the sealed log that more than one program has to agree on. Core
# (Ruby) writes the log, jwallet_recon and check_receipt.py (Python) check it, and so does the web app (TypeScript); the
# tests of all of them read this file. It must never change for a format that exists.
#
#   cd ruby/core && bundle exec ruby ../../test/ledger_log/vectors.rb
require "bundler/setup"
$LOAD_PATH.unshift(File.expand_path("../../ruby/core/lib", __dir__))
require "jwallet/core"
require "json"

b64 = ->(bytes) { [bytes].pack("m0") }
key = LedgerLog::SigningKey.new("not a secret, only for the tests".b)
origin = "jwallet/books/0a1b2c3d"
id = ->(number) { format("%08x-0000-4000-8000-000000000000", number) }

journal = { id: id[1], kind: "wallet_payment", reference_type: "payments.payment", reference_id: id[2], reverses_journal_id: nil,
            created_at: Time.at(1_798_000_000, 123_456) }
postings = [
  { id: id[12], ledger_account_id: id[22], owner_type: "merchant", owner_id: id[32], purpose: "pending", amount: 4805, currency: "USD" },
  { id: id[11], ledger_account_id: id[21], owner_type: "wallet", owner_id: id[31], purpose: "available", amount: -5000, currency: "USD" },
  { id: id[13], ledger_account_id: id[23], owner_type: "platform", owner_id: nil, purpose: "fee_revenue", amount: 195, currency: "USD" }
]
salt = OpenSSL::Digest::SHA256.digest("a salt")
entry = LedgerLog::Entry.new(journal, postings, salt)
leaves = Array.new(700) { |i| i == 300 ? entry.leaf : LedgerLog::Merkle.leaf("entry #{i}") }
stored = Object.new
stored.define_singleton_method(:get) do |level, index|
  next leaves.fetch(index) if level.zero?

  LedgerLog::Merkle.new(stored).join(level * 8, index)
end
tree = LedgerLog::Merkle.new(stored)
sizes = [1, 2, 3, 5, 8, 255, 256, 257, 301, 512, 513, 700]
note = key.checkpoint(origin, 700, tree.root(700))
parts = entry.parts.each_with_index.map do |part, i|
  i < 2 ? { text: part.text, salt: b64[part.salt] } : { hash: b64[part.hash_value] }
end

file = File.join(__dir__, "vectors.json")
# A signature is different every time it is made, so an existing one stays.
note = JSON.parse(File.read(file)).fetch("receipt").fetch("checkpoint") if File.exist?(file)
vectors = {
  entry: { journal: journal.merge(created_at_micros: 1_798_000_000_123_456).except(:created_at), postings:, salt: b64[salt],
           parts: entry.parts.map { { text: it.text, salt: b64[it.salt], hash: b64[it.hash_value] } }, leaf: b64[entry.leaf] },
  tree: { leaves: "entry N, for N from 0 to 699, and the entry above as number 300",
          roots: sizes.to_h { [it, b64[tree.root(it)]] },
          inclusion: [[0, 1], [0, 700], [255, 256], [256, 257], [300, 700], [699, 700], [512, 513], [4, 5]].map do |index, size|
            { index:, size:, path: tree.inclusion(index, size).map(&b64) }
          end,
          consistency: sizes.combination(2).map { |earlier, size| { earlier:, size:, path: tree.consistency(earlier, size).map(&b64) } } },
  receipt: { format: "jwallet-receipt-v1", entries: [{ parts:, index: 300, path: tree.inclusion(300, 700).map(&b64) }],
             checkpoint: note, public_key: b64[key.public_der] }
}
File.write(file, "#{JSON.pretty_generate(vectors)}\n")
