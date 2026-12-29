# frozen_string_literal: true

require "json"
require "jwallet"
require "webrick"

# A stand-in API that answers with the given replies; the last one repeats.
class FakeApi
  Seen = Struct.new(:verb, :url, :headers, :body)

  attr_reader :seen, :url
  attr_accessor :replies

  def initialize
    @seen = []
    @replies = [{}]
    started = Queue.new
    @server = WEBrick::HTTPServer.new(BindAddress: "127.0.0.1", Port: 0, AccessLog: [], Logger: WEBrick::Log.new(File::NULL),
                                      StartCallback: -> { started << true })
    @url = "http://127.0.0.1:#{@server.config[:Port]}"
    @server.mount_proc("/") { |request, response| answer(request, response) }
    @thread = Thread.new { @server.start }
    started.pop
  end

  def stop
    @server.shutdown
    @thread.join
  end

  private

  def answer(request, response)
    seen << Seen.new(request.request_method, request.unparsed_uri, request.header.transform_values(&:first), request.body)
    reply = replies.length > 1 ? replies.shift : replies.first
    response.status = reply.fetch(:status, 200)
    reply.fetch(:headers, {}).each { |name, value| response[name.to_s] = value }
    response.body = reply.fetch(:raw) { JSON.generate(reply.fetch(:body, {})) }
  end
end

RSpec.configure do |config|
  config.disable_monkey_patching!
  config.order = :random
end
