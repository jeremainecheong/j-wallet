COMPOSE := docker compose -f deploy/compose/docker-compose.yml
SQL     := $(COMPOSE) exec -T cockroach ./cockroach sql --insecure

.PHONY: up down reset migrate seed changefeeds sql proto test test-ruby test-python test-web lint

up:            ## start local infrastructure and wait until healthy
	$(COMPOSE) up -d --wait

down:          ## stop everything, keep data
	$(COMPOSE) down

reset:         ## stop everything and delete all data
	$(COMPOSE) down -v

migrate:       ## apply pending SQL migrations
	db/migrate.sh migrations

seed:          ## apply pending seed files
	db/migrate.sh seeds

changefeeds:   ## create the outbox -> Kafka changefeeds once
	@if [ "$$($(SQL) --format=tsv -e "SELECT count(*) FROM [SHOW CHANGEFEED JOBS] WHERE status = 'running';" | tail -n 1)" = "0" ]; then \
		$(SQL) < db/changefeeds.sql; else echo "changefeeds already running"; fi

sql:           ## open a SQL shell as root
	$(COMPOSE) exec cockroach ./cockroach sql --insecure -d jwallet

proto:         ## lint protos and regenerate the committed Ruby code
	cd proto && buf lint && buf format --diff --exit-code
	proto/generate.sh

test: test-ruby test-python test-web

test-ruby:
	@for d in ruby/gems/jwallet-shared ruby/gems/jwallet-ops ruby/core ruby/orchestrator ruby/stripe_bridge ruby/edge_api ruby/webhook_dispatcher; do \
		echo "== $$d"; (cd $$d && bundle install --quiet && bundle exec rspec) || exit 1; done

test-python:
	cd python && uv sync && uv run pytest

test-web:
	cd web && npm ci && npm run lint && npm test && npm run build

lint:
	cd ruby && bundle exec rubocop
	cd python && uv run ruff check . && uv run ruff format --check .
	cd web && npm run lint
