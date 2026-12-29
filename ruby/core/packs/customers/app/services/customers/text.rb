# frozen_string_literal: true

module Customers
  # Words a shop typed, before a customer or a colleague reads them.
  module Text
    MAX_TITLE = 60
    MAX_BODY = 400
    # Control characters can reorder or hide text. Line breaks are fine.
    HIDDEN = /[[\p{Cc}\p{Bidi_Control}]&&[^\n]]/
    # Messages come from jwallet's address, so they never carry a shop's own
    # links: the button opens a payment link of the shop or nothing. Mail apps
    # turn anything like name.ending into a link, so any ending counts; "back.See
    # you", a missing space, does not.
    LINK = %r{://|\bwww\.|[\p{L}\p{N}_-]\.(?:\p{Ll}{2,}|\p{Lu}{2,})(?!\p{L})}

    module_function

    def clean(text) = text.to_s.gsub("\r\n", "\n").gsub(HIDDEN, " ").squeeze(" ").gsub(/\n{3,}/, "\n\n").strip

    def message!(title, body)
      title = clean(title).tr("\n", " ")
      body = clean(body)
      raise InvalidRequest, "the title must be 1 to #{MAX_TITLE} characters" unless title.length.between?(1, MAX_TITLE)
      raise InvalidRequest, "the message must be 1 to #{MAX_BODY} characters" unless body.length.between?(1, MAX_BODY)
      if [title, body].any? { LINK.match?(it) }
        raise InvalidRequest, "a message cannot contain web addresses; add one of your payment links instead"
      end

      { title:, body: }
    end
  end
end
