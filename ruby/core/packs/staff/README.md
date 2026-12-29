# Staff

The people who stand at a shop's tills. They have a name and a four-digit PIN and need no email address. This is separate from the team
(accounts pack): a till is a device signed in by a team member, and the PIN says who is using it now.

- **`Staff.sign_in`** checks a PIN and returns a token for the till. Only its hash is kept. It lasts 16 hours, and ends when the person
  signs out, leaves or gets a new PIN.
- **Guessing a PIN**: every fifth wrong try in a row means a five-minute wait, and after twenty only a new PIN helps. Misses are counted in
  a transaction that commits before the refusal is raised.
- **Where they work**: a person with no locations works everywhere, one with locations only there.
- **A manager kept to some locations** (`within`) sees who works there, people who work everywhere included, and changes only people who
  work nowhere else (`staff_elsewhere`) and shifts worked there.
- **Shifts** (`Staff::Shifts`): off until the shop turns them on. One open shift per person; clocking in somewhere else ends the one before.
  Times set by hand keep who set them. A break is clocking out and in.
- **A shop without staff** works as before: the till asks for no PIN.
