# frozen_string_literal: true

require "jwallet_proto"
require_relative "tape"

module Jwallet
  module Core
    # Hands the tape to bin/shadow. The tape holds personal data and codes people sign in with, so its one caller
    # has a token of its own, and a core without that token has nobody who may read.
    class TapeService < Jwallet::Core::V1::TapeService::Service
      def initialize(tape)
        super()
        @tape = tape
      end

      def read_tape(request, _call)
        page = @tape.read(tape_id: request.tape_id, after: request.after)
        Jwallet::Core::V1::ReadTapeResponse.new(tape_id: page.tape_id, next: page.next, entries: page.entries, lost: page.lost,
                                                recorded_until_unix_nanos: page.until, more: page.more)
      end
    end
  end
end
