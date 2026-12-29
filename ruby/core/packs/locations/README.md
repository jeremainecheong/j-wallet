# Locations

The places a shop sells from: a name and an address.

- **Optional.** A shop without locations sells as it always did, and its orders have no `location_id`. The same goes for anything sold
  online by a shop that has them.
- **`orders.orders.location_id`** says where an order was taken. Sellers pass it to `Orders.create_within`, after `Locations.find!` has
  checked that the place belongs to the shop and is open.
- **Closing** a location keeps the row, so past orders still say where they were. Its name can be used again.
- A location belongs to a merchant, so test and live data have their own.
