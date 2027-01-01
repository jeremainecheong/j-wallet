# Staff

The people who work at a shop's tills. They have a name and a four-digit PIN and need no email address. Staff are separate from
the team (accounts pack): a till is a device signed in by a team member, and the PIN identifies who is using it.

- **`Staff.sign_in`** checks a PIN and returns a token for the till. Only its hash is stored. It lasts 16 hours, and ends when the
  person signs out, is removed or gets a new PIN.
- **PIN attempt limits**: every fifth wrong attempt in a row causes a five-minute wait, and after twenty the PIN must be replaced.
  Failed attempts are counted in a transaction that commits before the refusal is raised.
- **Locations**: a person with no locations can work at all of them, and one with locations only at those.
- **A manager restricted to some locations** (`within`) sees everyone who works there, including people who work at all locations.
  They can change only people who work nowhere else (`staff_elsewhere`) and shifts worked there.
- **Shifts** (`Staff::Shifts`): off by default. One open shift per person; clocking in at another location ends the previous
  shift. Manually entered times record who entered them. A break is a clock-out followed by a clock-in.
- **A shop without staff** works without PINs.
