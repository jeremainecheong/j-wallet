# frozen_string_literal: true

# Breaks core on purpose, for canary_drill.sh. FAULT is set when the image is built:
#   fail     1 in 10 payments ends in an error of ours
#   refuse   1 in 4 payments is refused as if there were not enough money
#   slow     every call takes 300 ms longer
#   crash    the process dies half a minute after it starts
#   never    the process never starts
module Fault
  KIND = ENV.fetch("FAULT")
  abort "this version cannot start" if KIND == "never"
  Thread.new { sleep(30) && Process.exit!(1) } if KIND == "crash"

  def request_response(request: nil, call: nil, method: nil, **)
    pays = method.name.to_s.match?(/pay|approve/i)
    raise GRPC::Internal, "broken on purpose" if KIND == "fail" && pays && rand < 0.1
    raise GRPC::FailedPrecondition, "broken on purpose" if KIND == "refuse" && pays && rand < 0.25

    sleep(0.3) if KIND == "slow"
    super
  end
end
Jwallet::Core::DatabaseErrors.prepend(Fault)
