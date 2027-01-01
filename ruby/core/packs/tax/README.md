# Tax

Sales tax: a shop's rates, and the tax included in each payment.

- **Rates are parts per million** (8.875% is 88,750), so rates are never rounded.
- **`Tax.quote` does all tax calculations.** Its input is the lines at the shop's prices; it returns what the customer pays for
  each line and the tax included. If a shop's prices exclude tax (`merchants.tax_inclusive` false), tax is added on top.
- **Tax is rounded once per rate and sale**, half up, then distributed over that rate's lines so that they add up to it exactly.
  `web/lib/tax.ts` does the same calculation for the till's screen; both read `spec/fixtures/tax_quotes.json`.
- **Orders keeps the lines** (`orders.order_lines`) with the rate at the time of sale. A rate change affects only later sales.
- **An amount without lines already includes tax.** Orders from the API and payment links state the price the customer pays. A
  shop that charges tax gets one line with its default rate treated as included, whatever its other price settings are.
- **Tips and gift cards are not taxed.** Tax on a gift card is due when it is spent.
- **A refund returns the same share of every line's tax**, calculated in the reports.

jwallet does not determine which rate applies. The shop sets it.
