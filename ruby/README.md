# Ruby services

Each app and gem here has its own `Gemfile` and RSpec suite (`bundle exec rspec` in its folder).

Linting is shared: `ruby/.rubocop.yml` is the only RuboCop configuration, and `ruby/Gemfile` holds
the lint tooling (RuboCop with the performance, RSpec and Sequel plugins). Run it from this folder:

```sh
bundle install
bundle exec rubocop        # or: bundle exec rubocop -a to apply safe fixes
```

Do not add a `.rubocop.yml` inside an app; change the shared one instead. Generated protobuf code in
`gems/jwallet-proto/lib/jwallet` is excluded.
