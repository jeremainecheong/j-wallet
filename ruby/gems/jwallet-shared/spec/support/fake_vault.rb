# frozen_string_literal: true

require "json"
require "socket"

# A Vault on a port of its own that hands out users one after another: core-1, core-2, ...
class FakeVault
  attr_reader :asked, :given_back
  attr_accessor :away, :lasts

  def initialize(lasts: 3600)
    @lasts = lasts
    @asked = []
    @given_back = []
    @server = TCPServer.new("127.0.0.1", 0)
    @thread = Thread.new { loop { answer(@server.accept) } }
  end

  def address = "http://127.0.0.1:#{@server.addr[1]}"
  def users = asked.count { it[:path] == "/v1/database/creds/core" }

  def stop
    @thread.kill
    @server.close
  end

  # What Kubernetes writes into the pod: only the name matters here, because the real Vault checks the rest.
  def self.pod_token(service)
    claims = JSON.generate("kubernetes.io" => { serviceaccount: { name: service } })
    ["e30", [claims].pack("m0").tr("+/", "-_").delete("="), "x"].join(".")
  end

  private

  def answer(socket)
    path = socket.gets.split[1]
    headers = {}
    while (line = socket.gets.chomp) != ""
      name, value = line.split(": ", 2)
      headers[name.downcase] = value
    end
    body = socket.read(headers["content-length"].to_i)
    return respond(socket, 503, {}) if away

    @asked << { path:, token: headers["x-vault-token"], body: }
    respond(socket, 200, result(path, headers))
  ensure
    socket.close
  end

  def result(path, headers)
    case path
    when "/v1/auth/kubernetes/login" then { auth: { client_token: "token-#{users + 1}" } }
    when "/v1/database/creds/core"
      { lease_duration: lasts, data: { username: "core-#{users}", password: "secret-#{users}" } }
    else
      @given_back << headers["x-vault-token"]
      {}
    end
  end

  def respond(socket, status, value)
    body = JSON.generate(value)
    socket.write("HTTP/1.1 #{status} X\r\nContent-Length: #{body.bytesize}\r\nConnection: close\r\n\r\n#{body}")
  end
end
