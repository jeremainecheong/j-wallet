# features

Feature flags per shop. Usage is documented at the top of `app/public/features.rb`, the list of features is in
`app/public/features/catalog.rb`, and the design is in [ADR 0027](../../../../docs/architecture/0027-features-have-switches.md).

- `Features::Live` caches the flags in memory and polls for changes twice a second.
- `Features::Watch` counts failures and turns a failing feature off. The server reports the outcome of each request to it
  (`lib/jwallet/core/feature_watch.rb`).
- `Features::Desk` is the staff interface, used from the console or with `bin/feature`.
