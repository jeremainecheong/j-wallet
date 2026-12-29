# frozen_string_literal: true

# Who is asking. Shared by the buyer API's queries and mutations.
module SignedIn
  private

  # The signed-in buyer's id, or an UNAUTHENTICATED or LOCKED error.
  def buyer_id!
    open_wallet!
    context[:buyer_id] or raise GraphQL::ExecutionError.new("Sign in to continue", extensions: { "code" => "UNAUTHENTICATED" })
  end

  # For what also works signed out: a locked wallet must not pass for a signed-out one.
  def open_wallet!
    return unless context[:locked_buyer_id]

    raise GraphQL::ExecutionError.new("Unlock your wallet to continue", extensions: { "code" => "LOCKED" })
  end
end
