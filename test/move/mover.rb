# frozen_string_literal: true

# bin/mover, but it can be told to die: MOVER_DIES_AT=close|drain|check|open|record
# kills the process with SIGKILL just before that step of its first switch.
require "bundler/setup"
$LOAD_PATH.unshift(File.expand_path("../../ruby/core/lib", __dir__))
require "jwallet/core"
require "jwallet/core/mover"

fatal = ENV.fetch("MOVER_DIES_AT", nil)
mover = Jwallet::Core::Mover.new(Jwallet::Core.db, step: ->(name) { Process.kill(:KILL, Process.pid) if name == fatal })
%w[INT TERM].each { |signal| trap(signal) { mover.stop } }
mover.run
