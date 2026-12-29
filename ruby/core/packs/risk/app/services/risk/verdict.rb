# frozen_string_literal: true

module Risk
  # The answer for one attempt. reasons: [{"rule", "points", "text"}].
  # sign_in: a guest who signs in may pay after all.
  Verdict = Data.define(:action, :score, :reasons, :sign_in) do
    def self.of(action, score: 0, reasons: [], sign_in: false) = new(action:, score:, reasons:, sign_in:)

    def self.for_reason(action, rule, text, score:)
      of(action, score:, reasons: [{ "rule" => rule, "points" => score, "text" => text }])
    end
  end
end
