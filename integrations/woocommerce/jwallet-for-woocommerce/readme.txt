=== jwallet for WooCommerce ===
Tags: payments, checkout, credit card, wallet, woocommerce
Requires at least: 6.4
Tested up to: 7.2
Requires PHP: 7.4
Stable tag: 1.0.0
License: GPL-2.0-or-later
License URI: https://www.gnu.org/licenses/gpl-2.0.html

Take cards and jwallet balances at your WooCommerce checkout.

== Description ==

* The checkout opens over your shop, or on a page of its own.
* Works with the classic checkout and the checkout made of blocks.
* Refund from the order page. Refunds made in the jwallet dashboard show up in WooCommerce too.
* A disputed order goes on hold, and back once it is settled.
* Test mode shows jwallet to your staff only, so you can try it in a shop that is open.

Prices must be in US dollars.

== Installation ==

1. In WordPress go to Plugins, Add New, Upload Plugin, and choose the zip file.
2. Activate it, then open WooCommerce, Settings, Payments, jwallet.
3. Paste your test key from the jwallet dashboard and save. The rest is set up for you.
4. Buy something from yourself with card 4242 4242 4242 4242.
5. When you are ready, paste your live key and switch the mode to Live.

== External services ==

This plugin sends each order's number, amount and currency to jwallet, where the buyer pays. It loads the jwallet checkout script on the payment page.

== Changelog ==

= 1.0.0 =
* First version.
