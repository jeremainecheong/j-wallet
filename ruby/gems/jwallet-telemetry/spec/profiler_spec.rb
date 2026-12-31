# frozen_string_literal: true

require "open3"
require "socket"
require "timeout"

# Each example in a process of its own: once it runs, the profiler watches a
# process for good, and whether it was loaded at all is part of the question.
RSpec.describe Jwallet::Telemetry::Profiler do
  def in_a_new_process(code, **env)
    lib = File.expand_path("../lib", __dir__)
    out, status = Open3.capture2e(env.transform_keys(&:to_s), RbConfig.ruby, "-I", lib, "-r", "jwallet/telemetry", "-e", code)
    expect(status).to be_success, out
    out
  end

  it "loads nothing without an address" do
    out = in_a_new_process(<<~RUBY, PYROSCOPE_SERVER_ADDRESS: nil)
      Jwallet::Telemetry.setup("spec")
      print [Jwallet::Telemetry::Profiler.on?, defined?(Pyroscope)].inspect
    RUBY
    expect(out).to eq("[false, nil]")
  end

  it "sends what the service was running, under its name and version" do
    server = TCPServer.new("127.0.0.1", 0)
    received = Thread.new do
      socket = server.accept
      head = +""
      head << socket.readline until head.end_with?("\r\n\r\n")
      body = socket.read(head[/content-length: (\d+)/i, 1].to_i)
      socket.write("HTTP/1.1 200 OK\r\ncontent-length: 0\r\nconnection: close\r\n\r\n")
      socket.close
      [head, body]
    end

    in_a_new_process(<<~RUBY, PYROSCOPE_SERVER_ADDRESS: "http://127.0.0.1:#{server.addr[1]}", JWALLET_VERSION: "abc123")
      Jwallet::Telemetry.setup("spec-service")
      def a_busy_method = 1_000.times.sum { it * it }
      finish = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 2
      a_busy_method while Process.clock_gettime(Process::CLOCK_MONOTONIC) < finish
      Jwallet::Telemetry::Profiler.stop
      sleep 1 # the last counts leave in the background
    RUBY

    head, body = Timeout.timeout(20) { received.value }
    expect(head).to start_with("POST /push.v1.PusherService/Push")
    body = Zlib.gunzip(body) if body.start_with?("\x1f\x8b".b)
    expect(body).to include("spec-service", "abc123")
  ensure
    server&.close
  end

  it "lets the service start when the server is away or the settings are wrong" do
    code = 'Jwallet::Telemetry.setup("spec"); print "\nstarted"'
    expect(in_a_new_process(code, PYROSCOPE_SERVER_ADDRESS: "http://127.0.0.1:1")).to end_with("started")
    out = in_a_new_process(code, PYROSCOPE_SERVER_ADDRESS: "http://127.0.0.1:1", PROFILE_HZ: "often")
    expect(out).to include("profiler.failed").and end_with("started")
  end
end
