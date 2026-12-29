# frozen_string_literal: true

module Support
  # Full names from encrypted columns.
  module Names
    module_function

    # table: as in the encryption context, for example "buyer_profiles".
    def read(table, id, row)
      cipher = Jwallet::Shared::FieldCipher.default
      %i[first_name last_name].filter_map { cipher.read(row[it], context: "#{table}.#{it}:#{id}") }.join(" ")
    rescue Jwallet::Shared::FieldCipher::Undecryptable
      "" # its key is no longer listed; the customer can still be opened
    end
  end
end
