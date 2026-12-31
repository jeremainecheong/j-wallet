# frozen_string_literal: true

# Many shops' servers in one, for test/recovery/queue_drill.sh. Takes webhooks, answers each after
# ANSWER_MS, and never answers /hang. GET /report says what came since GET /forget: how many events, how many of
# them twice, and how long each took from when it was written.
require "json"
require "socket"

ANSWER = Float(ENV.fetch("ANSWER_MS", "150")) / 1000
FIRST = {} # rubocop:disable Style/MutableConstant
# event id => seconds from written to here
AGAIN = Hash.new(0)
LOCK = Mutex.new
HANGING = Queue.new

def report
  LOCK.synchronize do
    waits = FIRST.values.sort
    at = ->(share) { waits[(waits.size * share).to_i]&.round(1) }
    { events: FIRST.size, twice: AGAIN.size, p50: at[0.5], p95: at[0.95], longest: waits.last&.round(1) }
  end
end

def take(id, body)
  waited = Time.now.to_f - JSON.parse(body).dig("data", "written_at")
  LOCK.synchronize { FIRST.key?(id) ? AGAIN[id] += 1 : FIRST[id] = waited }
end

def serve(client)
  verb, path = client.gets.to_s.split
  headers = {}
  while (line = client.gets&.chomp) && !line.empty?
    name, value = line.split(": ", 2)
    headers[name.downcase] = value
  end
  answer = "{}"
  if path == "/forget"
    LOCK.synchronize { [FIRST, AGAIN].each(&:clear) }
  elsif verb == "GET"
    answer = JSON.generate(report)
  else
    body = client.read(headers["content-length"].to_i)
    HANGING.pop if path == "/hang"
    take(headers.fetch("jwallet-event-id"), body)
    sleep ANSWER
  end
  client.write("HTTP/1.1 200 OK\r\nContent-Length: #{answer.bytesize}\r\nConnection: close\r\n\r\n#{answer}")
rescue SystemCallError, IOError
  nil # the sender went away
ensure
  client.close
end

server = TCPServer.new("0.0.0.0", 8080)
server.listen(1024)
loop { Thread.new(server.accept) { |client| serve(client) } }
