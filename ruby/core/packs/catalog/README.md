# Catalog

A shop's one product list, used by its till and its online store. The table is `orders.till_items`, named before the store existed.

- **Prices** always come from the catalog. `Catalog::Lines.price` turns product ids, choices and quantities into priced lines;
  prices shown on a screen are only compared with them.
- **Options**: a group is `ONE` (exactly one choice, the first is suggested) or `ANY`. A choice can only add to the price, so the
  product's own price is the "from" price. Ids do not change when the group is edited, so an open cart stays valid.
- **Stock** (`Catalog::Stock`) goes down in the transaction that starts a payment, and comes back if that payment falls through or
  the order is voided. The customer who starts paying first gets the last item, at the till or online. Lock order: order, then
  products by id.
- **Stock counts**: the screen sends the displayed count and the entered count, and the difference is applied, so sales made
  during the count are kept.
- **Tax**: `Catalog::Lines.price` also puts the tax on the lines (calculated by the tax pack). `total` uses the shop's prices, and
  `due` is what the customer pays.
- **Photos** are immutable: a new photo gets a new address, so each can be cached permanently.
