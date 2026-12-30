# frozen_string_literal: true

require "json"
require "socket"

RSpec.describe LedgerLog::Publisher, :db do
  # Answers as Rekor does: checks the signature, keeps what it is given, and answers 409 to a second copy.
  let(:rekor) { TCPServer.new("127.0.0.1", 0) }
  let(:kept) { {} }
  let(:key) { LedgerLog::SigningKey.new("k" * 32) }
  let(:publisher) { described_class.new(db, url: "http://127.0.0.1:#{rekor.addr[1]}", every: 3600) }

  before do
    LedgerLog.start_over(db, reason: "A spec began.", key:)
    @rekor = Thread.new { loop { answer(rekor.accept) } }
  end

  after { @rekor.kill } # rubocop:disable RSpec/InstanceVariable

  def answer(socket)
    verb, path = socket.gets.split
    length = 0
    while (line = socket.gets.chomp) != ""
      length = line.split.last.to_i if line.downcase.start_with?("content-length:")
    end
    status, headers, body = verb == "POST" ? take(socket.read(length)) : ["200 OK", "", kept.fetch(path)]
    socket.write("HTTP/1.1 #{status}\r\n#{headers}Content-Length: #{body.bytesize}\r\nConnection: close\r\n\r\n#{body}")
    socket.close
  end

  def take(body)
    spec = JSON.parse(body).fetch("spec")
    digest = spec.dig("data", "hash", "value")
    pem = spec.dig("signature", "publicKey", "content").unpack1("m0")
    signature = spec.dig("signature", "content").unpack1("m0")
    return ["400 Bad Request", "", "{}"] unless OpenSSL::PKey.read(pem).verify_raw("SHA256", signature, [digest].pack("H*"))

    path = "/api/v1/log/entries/#{digest}"
    return ["409 Conflict", "Location: #{path}\r\n", "{}"] if kept.key?(path)

    ["201 Created", "", kept[path] = JSON.generate(digest => { integratedTime: Time.now.to_i, logIndex: kept.size })]
  end

  def seal
    id = Jwallet::Shared::Db.transaction(db) do
      from, to = %w[stripe_pending fee_revenue].map { Ledger.platform_account(db, it, "USD") }
      Ledger.post(db, kind: "log_spec", reference_type: "spec", reference_id: SecureRandom.uuid, currency: "USD",
                      entries: { from => -1, to => 1 })
    end
    LedgerLog.seal(db, [id], key:)
  end

  it "publishes a checkpoint with the signature it already has, once an hour" do
    seal
    publisher.publish_if_due
    expect(LedgerLog.publications(db)).to match([include(size: 1, place: "REKOR", reference: kept.keys.first.split("/").last)])
    seal
    described_class.new(db, url: "http://127.0.0.1:1", every: 3600).publish_if_due
    expect(LedgerLog.publications(db).size).to eq(1)
  end

  it "takes the entry that is there when an earlier answer was lost" do
    seal
    publisher.publish
    db_admin = Sequel.connect(ENV.fetch("ADMIN_DATABASE_URL"))
    db_admin[LedgerLog::PUBLICATIONS].where(log_id: LedgerLog.current(db)[:id]).delete
    publisher.publish
    expect(LedgerLog.publications(db).size).to eq(1)
  ensure
    db_admin&.disconnect
  end

  it "holds up nothing when Rekor is away" do
    seal
    log = spy
    described_class.new(db, url: "http://127.0.0.1:1", log:).publish_if_due
    expect(log).to have_received(:warn).with(include(event: "ledger_log.not_published"))
  end

  it "is off unless it is turned on" do
    expect(described_class.from_env(db, log: nil, env: {})).to be_nil
    expect(described_class.from_env(db, log: nil, env: { "LEDGER_LOG_PUBLISH" => "rekor" })).to be_a(described_class)
  end
end
