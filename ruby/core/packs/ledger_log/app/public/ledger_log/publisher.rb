# frozen_string_literal: true

require "base64"
require "json"
require "net/http"

module LedgerLog
  # Puts checkpoints into Rekor, the public log that Sigstore runs for signed
  # software, for good and at no cost. Nobody here can take one out again, so
  # we cannot show one history today and another one tomorrow, or two people
  # two different ones: every checkpoint we ever published can be listed by our
  # public key.
  #
  # What goes there is the hash of the checkpoint's text, our signature on it
  # and our public key. Nothing about payments, not even how many.
  #
  # It is off unless somebody turns it on, because it cannot be undone.
  class Publisher
    PLACE = "REKOR"
    URL = "https://rekor.sigstore.dev"
    EVERY = 3600
    PATIENCE = 20
    JSON_BOTH_WAYS = { "Content-Type" => "application/json", "Accept" => "application/json" }.freeze

    class Refused < Error; end

    # nil when it is off.
    def self.from_env(db, log:, env: ENV)
      return unless env["LEDGER_LOG_PUBLISH"].to_s.downcase == "rekor"

      new(db, url: env.fetch("LEDGER_LOG_REKOR_URL", URL), every: Integer(env.fetch("LEDGER_LOG_PUBLISH_SECONDS", EVERY.to_s)),
              log:)
    end

    def initialize(db, url: URL, every: EVERY, log: nil)
      @db = db
      @url = URI(url)
      @every = every
      @log = log
      @looked_at = nil
    end

    # Sealing goes on whatever happens here; the next try is a tenth of the time away.
    def publish_if_due
      return if @looked_at && now - @looked_at < @every / 10.0

      @looked_at = now
      publish if due?
    rescue Refused, SystemCallError, SocketError, IOError, Timeout::Error, OpenSSL::SSL::SSLError, JSON::ParserError => e
      @log&.warn(event: "ledger_log.not_published", error: e.class.name, message: e.message)
    end

    # Puts the newest checkpoint there now. Returns its row, or nil when it is there already.
    def publish
      head = LedgerLog.head(@db) or return
      return if @db[PUBLICATIONS].where(log_id: head.log_id, size: head.size, place: PLACE).any?

      reference, entry = submit(head)
      row = { log_id: head.log_id, size: head.size, place: PLACE, reference:, receipt: Sequel.cast(JSON.generate(entry), :jsonb),
              published_at: Time.at(entry.fetch("integratedTime")) }
      @db[PUBLICATIONS].insert_conflict.insert(row)
      @log&.info(event: "ledger_log.published", size: head.size, reference:)
      row
    end

    private

    def due?
      last = @db[PUBLICATIONS].where(log_id: LedgerLog.current(@db)&.fetch(:id), place: PLACE).max(:published_at)
      last.nil? || Time.now - last >= @every
    end

    # [what Rekor calls the entry, the entry]. Rekor answers 409 with the
    # address of an entry it already has.
    def submit(head)
      answer = request(Net::HTTP::Post.new("/api/v1/log/entries", JSON_BOTH_WAYS), JSON.generate(proposal(head)))
      answer = request(Net::HTTP::Get.new(answer["location"], JSON_BOTH_WAYS)) if answer.is_a?(Net::HTTPConflict)
      raise Refused, "Rekor answered #{answer.code}: #{answer.body.to_s[0, 200]}" unless answer.is_a?(Net::HTTPSuccess)

      JSON.parse(answer.body).first
    end

    # Our signature on the checkpoint's text is, as it is, the signature Rekor asks for.
    def proposal(head)
      text, signature = head.note.split("\n\n")
      pem = OpenSSL::PKey.read(head.public_key).public_to_pem
      { kind: "hashedrekord", apiVersion: "0.0.1", spec: {
        data: { hash: { algorithm: "sha256", value: OpenSSL::Digest::SHA256.hexdigest("#{text}\n") } },
        signature: { content: Base64.strict_encode64(Base64.strict_decode64(signature.split.last)[4..]),
                     publicKey: { content: Base64.strict_encode64(pem) } }
      } }
    end

    def request(request, body = nil)
      request.body = body
      Net::HTTP.start(@url.host, @url.port, use_ssl: @url.scheme == "https", open_timeout: PATIENCE,
                                            read_timeout: PATIENCE) do |http|
        http.request(request)
      end
    end

    def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end
end
