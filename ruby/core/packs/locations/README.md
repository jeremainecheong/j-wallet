# Locations

The places a shop sells from: a name and an address.

- **Optional.** Orders of a shop without locations have no `location_id`. The same applies to online sales of a shop that has
  locations.
- **`orders.orders.location_id`** records where an order was taken. Callers pass it to `Orders.create_within`, after
  `Locations.find!` has checked that the location belongs to the shop and is open.
- **Closing** a location keeps the row, so past orders keep their location. Its name can be used again.
- A location belongs to a merchant, so test and live data have their own.
