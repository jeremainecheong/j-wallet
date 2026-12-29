# Tax

A shop's sales tax rates, and how much of what a customer pays is tax.

- **Rates are parts per million** (8.875% is 88,750), so no rate is ever rounded.
- **`Tax.quote` does all the sums.** Give it lines priced the shop's way; it answers with what the customer pays for each and the tax
  inside that. Shops whose prices leave tax out (`merchants.tax_inclusive` false) get it added on top.
- **Tax is rounded once per rate and sale**, half up, then shared over that rate's lines so they add up to it exactly.
  `web/lib/tax.ts` does the same sum for the till's screen; both read `spec/fixtures/tax_quotes.json`.
- **Orders keeps the lines** (`orders.order_lines`) with the rate as it was. Changing a rate changes the next sale, never a past one.
- **An amount on its own already has the tax in it.** Orders from the API, and payment links, name the price the customer pays, so a
  shop that charges tax gets one line with its default rate counted as included, whatever its prices do elsewhere.
- **Tips and gift cards are not taxed.** The gift card's tax is due when it is spent.
- **A refund gives back the same share of every line's tax**, worked out when it is reported.

jwallet does not know which rate a shop must charge. The shop says.
