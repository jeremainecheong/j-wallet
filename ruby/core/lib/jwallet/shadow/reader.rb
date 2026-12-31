# frozen_string_literal: true

require "jwallet_proto"

module Jwallet
  module Shadow
    # Reads the tape of one running core from now on, without gaps. If there
    # is one, because core started again or we were too slow, torn says why.
    class Reader
      attr_reader :torn, :until

      # Between two looks. Core needs its threads for its customers.
      PAUSE = 0.2
      TRIES = 8

      def initialize(address, stub: nil)
        @stub = stub || CoreStub.build(Jwallet::Core::V1::TapeService, address, caller: "shadow")
        @entries = Queue.new
        @until = 0
        @address = address
      end

      # Returns once the recording has begun.
      def start
        page = read("", 0)
        @thread = Thread.new { follow(page) }
        self
      end

      def stop
        @stopped = true
        @thread.join
      end

      # A running core always has more to tell.
      def ended? = false

      # Everything that has arrived.
      def take = Array.new(@entries.size) { @entries.pop }

      private

      def follow(page)
        id = page.tape_id
        until @stopped || @torn
          page.entries.each { @entries << it }
          @until = page.recorded_until_unix_nanos unless page.more
          sleep(PAUSE) unless page.more
          page = read(id, page.next)
          @torn = "the running core at #{@address} started again" if page.tape_id != id
          @torn = "the running core had to leave out #{page.lost} calls" if page.lost.positive?
        end
      rescue GRPC::BadStatus => e
        @torn = "the running core at #{@address} did not answer: #{e.message}"
      end

      # A busy core turns callers away, this one first. The recording goes on meanwhile, and the same page can be asked
      # for again, as long as it is soon enough for the tape's lease.
      def read(tape_id, after)
        tries ||= 0
        @stub.read_tape(Jwallet::Core::V1::ReadTapeRequest.new(tape_id:, after:), deadline: Time.now + 3)
      rescue GRPC::ResourceExhausted, GRPC::Unavailable, GRPC::DeadlineExceeded
        raise if (tries += 1) > TRIES

        sleep(0.1 * tries)
        retry
      end
    end

    # A tape in a file, read like a running one.
    class KeptTape
      Page = Jwallet::Core::V1::ReadTapeResponse

      def self.write(file, entries)
        return if entries.empty?

        bytes = Page.encode(Page.new(entries:))
        file.write([bytes.bytesize].pack("N"), bytes)
        file.flush
      end

      def initialize(path)
        @file = File.open(path, "rb")
      end

      def take
        entries = []
        while (size = @file.read(4)&.unpack1("N"))
          entries.concat(Page.decode(@file.read(size)).entries.to_a)
        end
        entries
      end

      def ended? = @file.eof?
      def until = Float::INFINITY
      def torn = nil
      def stop = @file.close
    end
  end
end
