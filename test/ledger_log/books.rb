# frozen_string_literal: true

# The Ruby half of attack.sh, always on a database of its own.
#
#   ruby books.rb write 3000             posts so many invented payments, all of a day ago
#   ruby books.rb look '{...}'           what the site would show: the record, the receipt of a journal, the way from an
#                                        earlier size to now. {"journal": id, "size": n or null}
#   ruby books.rb forge JOURNAL          what somebody with the database and the signing key would do: change an amount,
#                                        throw the log away and seal the new past under the old name, all of it signed

require "bundler/setup"
$LOAD_PATH.unshift(File.expand_path("../../ruby/core/lib", __dir__))
require "json"
require "jwallet/core"

Db = Jwallet::Shared::Db
db = Jwallet::Core.db
admin = -> { Sequel.connect(ENV.fetch("ADMIN_DATABASE_URL")) }

case ARGV.shift
when "write"
  random = Random.new(1)
  Integer(ARGV.first).times.each_slice(100) do |some|
    Db.transaction(db) do
      from, to = %w[stripe_pending fee_revenue].map { Ledger.platform_account(db, it, "USD") }
      some.each do
        cents = random.rand(100..20_000)
        Ledger.post(db, kind: "wallet_payment", reference_type: "drill", reference_id: SecureRandom.uuid, currency: "USD",
                        entries: { from => -cents, to => cents })
      end
    end
  end
  admin.call.run("UPDATE ledger.journals SET created_at = created_at - INTERVAL '1 day' WHERE true")
when "look"
  JSON.parse(ARGV.first, symbolize_names: true) => { journal:, size: }
  head = LedgerLog.head(db)
  _, (proof, *) = LedgerLog.proofs(db, [journal]) { true }
  path = size && size < head.size ? LedgerLog.consistency(db, origin: head.origin, earlier: size, size: head.size) : []
  parts = proof&.parts&.map { it.text ? { text: it.text, salt: [it.salt].pack("m0") } : { hash: [it.digest].pack("m0") } }
  record = { checkpoint: head.note, public_key: [head.public_key].pack("m0"), ended: [] }
  receipt = proof && { format: Receipts::FORMAT, **record.slice(:checkpoint, :public_key),
                       entries: [{ parts:, index: proof.index, path: proof.path.map { [it].pack("m0") } }] }
  puts JSON.generate(record:, receipt:, path: path.map { [it].pack("m0") })
when "forge"
  log = LedgerLog.current(db)
  root = admin.call
  order = root[LedgerLog::ENTRIES].where(log_id: log[:id]).order(:idx).select_map(:journal_id)
  root[Sequel[:ledger][:postings]].where(journal_id: ARGV.first).update(amount: Sequel[:amount] * 2)
  [LedgerLog::ENTRIES, LedgerLog::NODES, LedgerLog::CHECKPOINTS].each { root[it].where(log_id: log[:id]).delete }
  order.each_slice(256) { LedgerLog.seal(db, it) }
end
