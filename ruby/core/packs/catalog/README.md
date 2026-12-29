# Catalog

A shop's one product list, used by its till and its online store. The table is `orders.till_items`, named before the store existed.

- **Prices** always come from here. `Catalog::Lines.price` turns product ids, choices and quantities into priced lines; what a screen
  showed is only ever compared with them.
- **Options**: a group is `ONE` (exactly one choice, the first is suggested) or `ANY`. A choice adds to the price, never takes away, so the
  product's own price is the "from" price. Ids are given once and kept when the group is edited, so an open cart stays valid.
- **Stock** (`Catalog::Stock`) goes down in the transaction that starts a payment, and comes back if that payment falls through or the
  order is voided. Whoever starts paying first gets the last one, at the till or online. Locks go order, then products in id order.
- **Counting**: the screen sends what it showed and what was typed, and the difference is applied. Sales made while someone was
  typing are kept.
- **Tax**: `Catalog::Lines.price` also puts the tax on the lines (the tax pack does the sum). `total` is at the shop's prices, `due` what the
  customer pays.
- **Photos** are never changed, only replaced, so their address can be cached for good.
