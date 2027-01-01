# frozen_string_literal: true

require "cgi/escape"

module Jwallet
  module Mailer
    # The email layout: a piece of the burgundy leather as the header, with
    # the headline and amount, a white body, burgundy pill buttons. Tables and
    # inline styles because mail clients drop most else; the style block only
    # adds what may be missing (dark mode, small screens).
    class Layout
      SANS = "'Hanken Grotesk',-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,Helvetica,Arial,sans-serif"
      INK = "#5f0c27"
      TEXT = "#260c13"
      MUTED = "#74535a"
      LINE = "#eddfe1"

      def initialize(content, web_base_url:)
        @content = content
        @web = web_base_url
      end

      def html
        <<~HTML
          <!doctype html>
          <html lang="en">
          <head>
          <meta charset="utf-8">
          <meta name="viewport" content="width=device-width,initial-scale=1">
          <meta name="color-scheme" content="light dark">
          <meta name="supported-color-schemes" content="light dark">
          <title>#{h(@content.subject)}</title>
          <style>
          @font-face { font-family: 'Hanken Grotesk'; font-weight: 100 900; src: url('#{h(@web)}/fonts/hanken-grotesk.woff2') format('woff2'); }
          @media (prefers-color-scheme: dark) {
            .page { background: #1a0309 !important; }
            .card { background: #2b0a16 !important; }
            .ink { color: #ffffff !important; }
            .muted { color: #f3cfd9 !important; }
            .line { border-color: #4b2733 !important; }
            .chip { background: #3d0a20 !important; }
            .button { background: #f59db4 !important; color: #2a0816 !important; }
          }
          @media (max-width: 520px) {
            .pad { padding-left: 24px !important; padding-right: 24px !important; }
            .title { font-size: 28px !important; }
          }
          </style>
          </head>
          <body class="page" style="margin:0;padding:0;background:#fbf0f2;-webkit-text-size-adjust:100%;">
          <div style="display:none;max-height:0;overflow:hidden;opacity:0;">#{h(@content.preview)}#{'&#8199;&#847;' * 60}</div>
          <table role="presentation" class="page" width="100%" cellpadding="0" cellspacing="0" style="background:#fbf0f2;">
          <tr><td align="center" style="padding:32px 12px 40px;">
          <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="max-width:520px;">
          <tr><td class="pad" bgcolor="#{INK}" background="#{h(@web)}/email/leather.jpg" style="#{header_style}">
          #{header}
          </td></tr>
          <tr><td class="card pad" style="background:#ffffff;border-radius:0 0 28px 28px;padding:28px 36px 36px;">
          #{@content.blocks.map { |block| html_block(*block) }.join("\n")}
          </td></tr>
          <tr><td class="pad muted" style="padding:24px 36px 0;font:14px/21px #{SANS};color:#{MUTED};text-align:center;">
          #{h(@content.reason)}<br>jwallet is a demo. No real money moves.
          </td></tr>
          </table>
          </td></tr>
          </table>
          </body>
          </html>
        HTML
      end

      def text
        lines = ["jwallet", "", @content.title, @content.amount, ""].compact
        @content.blocks.each { |block| lines.push(*text_block(*block), "") }
        lines.push("--", @content.reason, "jwallet is a demo. No real money moves.")
        "#{lines.join("\n")}\n"
      end

      private

      def h(value) = CGI.escapeHTML(value.to_s)

      def header_style
        "background-color:#{INK};background-image:url('#{h(@web)}/email/leather.jpg');" \
          "background-size:cover;background-position:center;" \
          "border-radius:28px 28px 0 0;padding:32px 36px 36px;"
      end

      def header
        amount = @content.amount && <<~HTML.chomp
          <div style="margin-top:14px;font:600 44px/48px #{SANS};letter-spacing:-1.5px;color:#ffffff;font-variant-numeric:tabular-nums;">#{h(@content.amount)}</div>
        HTML
        <<~HTML.chomp
          <img src="#{h(@web)}/brand/email-logo.png" width="102" height="32" alt="jwallet"
               style="display:block;border:0;font:700 19px/32px #{SANS};color:#ffffff;">
          <div style="margin-top:44px;font:500 14px/20px #{SANS};color:#f3cfd9;">#{h(@content.eyebrow)}</div>
          <div class="title" style="margin-top:8px;font:600 32px/1.12 #{SANS};letter-spacing:-1px;color:#ffffff;">#{h(@content.title)}</div>
          #{amount}
        HTML
      end

      def html_block(kind, *) = send(:"html_#{kind}", *)

      def html_text(value)
        %(<p class="ink" style="margin:0 0 18px;font:16px/25px #{SANS};color:#{TEXT};">#{h(value)}</p>)
      end

      def html_note(value)
        %(<p class="muted" style="margin:18px 0 0;font:14px/21px #{SANS};color:#{MUTED};">#{h(value)}</p>)
      end

      def html_rows(rows)
        cells = rows.map do |label, value|
          <<~HTML.chomp
            <tr><td class="muted line" style="padding:13px 12px 13px 0;border-bottom:1px solid #{LINE};font:14px/20px #{SANS};color:#{MUTED};vertical-align:top;">#{h(label)}</td>
            <td class="ink line" align="right" style="padding:13px 0;border-bottom:1px solid #{LINE};font:500 14px/20px #{SANS};color:#{TEXT};font-variant-numeric:tabular-nums;word-break:break-word;">#{h(value)}</td></tr>
          HTML
        end
        <<~HTML.chomp
          <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="margin:0 0 24px;">#{cells.join("\n")}</table>
        HTML
      end

      # One selectable run of digits: spaces would be copied along with it.
      def html_code(value)
        <<~HTML.chomp
          <div class="chip ink" style="margin:0 0 20px;padding:22px 12px;border-radius:18px;background:#fbf0f2;text-align:center;font:600 38px/44px #{SANS};letter-spacing:10px;text-indent:10px;color:#{INK};font-variant-numeric:tabular-nums;">#{h(value)}</div>
        HTML
      end

      def html_button(label, url)
        <<~HTML.chomp
          <table role="presentation" width="100%" cellpadding="0" cellspacing="0"><tr><td align="center">
          <a class="button" href="#{h(url)}" style="display:block;padding:15px 24px;border-radius:999px;background:#{INK};color:#ffffff;font:600 16px/22px #{SANS};text-decoration:none;text-align:center;">#{h(label)}</a>
          </td></tr></table>
        HTML
      end

      # A quiet way out below the rest.
      def html_link(label, url)
        <<~HTML.chomp
          <p class="muted" style="margin:18px 0 0;font:14px/21px #{SANS};text-align:center;"><a class="muted" href="#{h(url)}" style="color:#{MUTED};text-decoration:underline;">#{h(label)}</a></p>
        HTML
      end

      def text_block(kind, *args)
        case kind
        when :rows then args.first.map { |label, value| "#{label}: #{value}" }
        when :button, :link then ["#{args[0]}: #{args[1]}"]
        else args
        end
      end
    end
  end
end
