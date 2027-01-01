# frozen_string_literal: true

require "cgi/escape"

module Jwallet
  module Mailer
    # The email layout: white paper on a pale sage ground, with a strip of the
    # wallet's leather along its top, the headline and amount under it, and a
    # sage pill button. Tables and inline styles because mail clients drop most
    # else; the style block only adds what may be missing (dark mode, small
    # screens).
    class Layout
      SANS = "'Hanken Grotesk',-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,Helvetica,Arial,sans-serif"
      # Our own letters for the title, the amount and a code. Where a mail client drops them, the next one is bold too.
      DISPLAY = "'Jwallet Display',#{SANS}".freeze
      SAGE = "#455d49"
      LEATHER = "#96a48d"
      GROUND = "#e6ece3"
      TEXT = "#161a17"
      MUTED = "#59605a"
      LINE = "#e1e5df"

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
          @font-face { font-family: 'Jwallet Display'; font-weight: 700; src: url('#{h(@web)}/fonts/jwallet-display.woff2') format('woff2'); }
          @media (prefers-color-scheme: dark) {
            .page { background: #0f1210 !important; }
            .card { background: #1b201c !important; }
            .ink { color: #ffffff !important; }
            .muted { color: #b9c0b8 !important; }
            .line { border-color: #333a34 !important; }
            .chip { background: #2a312b !important; }
            .button { background: #b9c8b1 !important; color: #161a17 !important; }
          }
          @media (max-width: 520px) {
            .pad { padding-left: 24px !important; padding-right: 24px !important; }
            .title { font-size: 28px !important; }
          }
          </style>
          </head>
          <body class="page" style="margin:0;padding:0;background:#{GROUND};-webkit-text-size-adjust:100%;">
          <div style="display:none;max-height:0;overflow:hidden;opacity:0;">#{h(@content.preview)}#{'&#8199;&#847;' * 60}</div>
          <table role="presentation" class="page" width="100%" cellpadding="0" cellspacing="0" style="background:#{GROUND};">
          <tr><td align="center" style="padding:32px 12px 40px;">
          <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="max-width:520px;">
          <tr><td class="pad" bgcolor="#{LEATHER}" background="#{h(@web)}/email/leather.jpg" style="#{strip_style}">
          <img src="#{h(@web)}/brand/email-jwallet.png" width="101" height="32" alt="jwallet"
               style="display:block;border:0;font:700 19px/32px #{SANS};color:#17211a;">
          </td></tr>
          <tr><td class="card pad" style="background:#ffffff;border-radius:0 0 28px 28px;padding:36px;">
          #{header}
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

      def strip_style
        "background-color:#{LEATHER};background-image:url('#{h(@web)}/email/leather.jpg');" \
          "background-size:cover;background-position:center;" \
          "border-radius:28px 28px 0 0;padding:20px 36px;"
      end

      def header
        amount = @content.amount && <<~HTML.chomp
          <div class="ink" style="margin-top:12px;font:700 48px/56px #{DISPLAY};letter-spacing:-0.5px;color:#{TEXT};font-variant-numeric:tabular-nums;">#{h(@content.amount)}</div>
        HTML
        <<~HTML.chomp
          <div class="muted" style="font:500 14px/20px #{SANS};color:#{MUTED};">#{h(@content.eyebrow)}</div>
          <div class="title ink" style="margin-top:6px;font:700 31px/1.12 #{DISPLAY};color:#{TEXT};">#{h(@content.title)}</div>
          #{amount}
          <div style="height:28px;line-height:28px;">&#8202;</div>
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
          <div class="chip ink" style="margin:0 0 20px;padding:22px 12px;border-radius:20px;background:#{GROUND};text-align:center;font:700 36px/44px #{DISPLAY};letter-spacing:10px;text-indent:10px;color:#{TEXT};font-variant-numeric:tabular-nums;">#{h(value)}</div>
        HTML
      end

      def html_button(label, url)
        <<~HTML.chomp
          <table role="presentation" width="100%" cellpadding="0" cellspacing="0"><tr><td align="center">
          <a class="button" href="#{h(url)}" style="display:block;padding:15px 24px;border-radius:999px;background:#{SAGE};color:#ffffff;font:600 16px/22px #{SANS};text-decoration:none;text-align:center;">#{h(label)}</a>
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
