# frozen_string_literal: true

module PaymentLinks
  # What a merchant writes on a link. Buyers and emails show it, so control
  # characters (which can reorder or hide text) do not get in.
  module Text
    HIDDEN = /[\p{Cc}\p{Bidi_Control}]/

    module_function

    def title!(text)
      title = clean(text)
      raise InvalidRequest, "title is required" if title.empty?
      raise InvalidRequest, "title must be at most #{MAX_TITLE} characters" if title.length > MAX_TITLE

      title
    end

    def description!(text)
      description = clean(text)
      return description if description.length <= MAX_DESCRIPTION

      raise InvalidRequest, "description must be at most #{MAX_DESCRIPTION} characters"
    end

    def clean(text) = text.to_s.gsub(HIDDEN, " ").squeeze(" ").strip
    private_class_method :clean
  end
end
