# features

Which shops have a feature. The rules for asking are at the top of `app/public/features.rb`, the list is in `app/public/features/catalog.rb`, and the
reasons are in [ADR 0027](../../../../docs/architecture/0027-features-have-switches.md).

- `Features::Live` keeps the switches in memory and looks for changes twice a second.
- `Features::Watch` counts what fails and turns a feature off. The server tells it how each request ended (`lib/jwallet/core/feature_watch.rb`).
- `Features::Desk` is what staff see and change, from the console or with `bin/feature`.
