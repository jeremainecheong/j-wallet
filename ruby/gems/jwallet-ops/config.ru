# frozen_string_literal: true

# Standalone ops API for local development, until edge_api mounts it:
#   OPS_DATABASE_URL=postgresql://ops_reader@localhost:26257/jwallet?sslmode=disable \
#   OPS_API_TOKEN=dev-ops-token bundle exec rackup -p 4100
require_relative "lib/jwallet/ops"

run Jwallet::Ops::GraphqlApp.new(db: Jwallet::Ops::ReadDb.connect)
