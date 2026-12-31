# frozen_string_literal: true

require "grpc"
require "jwallet_proto"
require_relative "names"
require_relative "tree"

module Jwallet
  module Shadow
    # What was answered: a tree, or how it was refused.
    Answer = Data.define(:tree, :code, :error_code, :message, :ms) do
      def self.refused(code, error_code, message, took = 0)
        new(tree: nil, code:, error_code: error_code.to_s, message: message.to_s, ms: took)
      end

      def self.said(message, took = 0) = new(tree: Tree.of(message), code: 0, error_code: "", message: "", ms: took)

      def comparable
        # What an unforeseen error says is about our code, not an answer to anybody.
        { "code" => code, "error_code" => error_code, "message" => code == GRPC::Core::StatusCodes::UNKNOWN ? "" : message,
          "answer" => tree }
      end

      # DEADLINE_EXCEEDED, RESOURCE_EXHAUSTED, ABORTED, UNAVAILABLE
      def passing? = [4, 8, 10, 14].include?(code)
    end

    # One version of core on its own copy of the database.
    class Side
      # The ids of the real traffic, and what they are called here.
      attr_reader :names

      PATIENCE = 120
      TRIES = 6

      def initialize(address)
        @address = address
        @names = Names.new
        @stubs = {}
        @lock = Mutex.new
      end

      # entry: a TapeEntry. request: its request, decoded; it is left as it is.
      def ask(entry, request)
        question = Tree.rewrite!(request.class.decode(request.class.encode(request))) { @names.translate(it) }
        stub = stub(entry.service, entry.caller)
        metadata = { "x-risk-address" => entry.risk_address, "x-risk-device" => entry.risk_device }.reject { |_, v| v.empty? }
        patiently { once(stub, GRPC::GenericService.underscore(entry.rpc), question, metadata) }
      end

      private

      # Both copies are busy at times, and that is no answer. Only a call that reached nobody or changed nothing is asked again.
      def patiently
        TRIES.times do |i|
          answer = yield
          return answer unless answer.passing? && answer.code != 4 && i < TRIES - 1

          sleep(0.05 * (2**i))
        end
      end

      def once(stub, method, question, metadata)
        started = now
        reply = stub.public_send(method, question, metadata:, deadline: Time.now + PATIENCE)
        Answer.said(reply, now - started)
      rescue GRPC::BadStatus => e
        Answer.refused(e.code, e.metadata.to_h["error-code"], e.details, now - started)
      end

      def stub(service, caller)
        @lock.synchronize do
          @stubs[[service, caller]] ||= CoreStub.build(Shadow.service(service), @address, caller:)
        end
      end

      def now = Process.clock_gettime(Process::CLOCK_MONOTONIC, :float_millisecond)
    end

    # "jwallet.core.v1.OrdersService" to the module generated for it, nil when this version has no such service.
    def self.service(name)
      name = name.split(".").last
      Jwallet::Core::V1.const_get(name) if Jwallet::Core::V1.const_defined?(name)
    end
  end
end
