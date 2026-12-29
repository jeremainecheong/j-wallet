# frozen_string_literal: true

# Ops console sessions, checked by core on every request so that ending one
# takes effect at once. If core cannot answer, no one gets in.
module OperatorSessions
  V1 = Jwallet::Core::V1

  module_function

  # The operator behind a live session, or nil. operation names what they are
  # looking at; core records it in the audit log.
  def authenticate(token:, operation: "", target: "", ip: "")
    request = V1::AuthenticateOperatorRequest.new(token: text(token), operation: text(operation), target: text(target),
                                                  ip: text(ip))
    CoreClient.operators.authenticate_operator(request, deadline: CoreClient.deadline).operator
  rescue GRPC::BadStatus => e
    Rails.logger.warn("operator session check failed: #{e.class}") unless e.is_a?(GRPC::Unauthenticated)
    nil
  end

  # Protobuf strings must be valid UTF-8; headers need not be.
  def text(value) = value.to_s.dup.force_encoding(Encoding::UTF_8).scrub[0, 500]
end
