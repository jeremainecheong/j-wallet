# frozen_string_literal: true

module Support
  # Personal details for staff whose role only looks: enough to tell two
  # customers apart, not enough to write to them.
  module Privacy
    module_function

    # "Ines Calder" is "I. C."
    def name(text) = text.to_s.split.map { "#{it[0]}." }.join(" ")

    # "ines.calder@example.com" is "i***@example.com".
    def email(text)
      local, domain = text.to_s.split("@", 2)
      domain ? "#{local[0]}***@#{domain}" : ""
    end
  end
end
