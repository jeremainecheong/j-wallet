COMPOSE := docker compose -f deploy/compose/docker-compose.yml
SQL     := $(COMPOSE) exec -T cockroach ./cockroach sql --insecure
# Every process on top of the infrastructure. Stripe goes to the offline fake
# unless STRIPE=sandbox (then sk_test_ keys come from .env).
STACK   := docker compose $(if $(wildcard .env),--env-file .env) -f deploy/compose/docker-compose.yml \
           -f deploy/compose/docker-compose.apps.yml \
           $(if $(filter sandbox,$(STRIPE)),-f deploy/compose/docker-compose.sandbox.yml) \
           $(if $(filter 1,$(FRAUD_WATCH)),-f deploy/compose/docker-compose.fraud-watch.yml) \
           $(if $(OBSERVE),-f deploy/compose/docker-compose.observability.yml)

# The demo's people live through days in minutes, so there a check may come days late.
DEMO    := FRAUD_WATCH_LATE_SECONDS=$${FRAUD_WATCH_LATE_SECONDS:-259200} DEMO_UTC_OFFSET=$${DEMO_UTC_OFFSET:-$$(date +%z)} docker compose -f deploy/compose/docker-compose.yml \
           -f deploy/compose/docker-compose.apps.yml -f deploy/compose/docker-compose.demo.yml \
           $(if $(filter 0,$(FRAUD_WATCH)),,-f deploy/compose/docker-compose.fraud-watch.yml)

ENGINE  := docker compose -f deploy/compose/docker-compose.yml -f deploy/compose/docker-compose.engine.yml

LAKE    := docker compose -f deploy/compose/docker-compose.yml -f deploy/compose/docker-compose.lake.yml

# For everything that runs jwallet-loadgen.
LOADGEN := ADMIN_DATABASE_URL=$${ADMIN_DATABASE_URL:-postgresql://root@localhost:26257/jwallet?sslmode=disable} \
           CORE_TOKEN_LOADGEN=$${CORE_TOKEN_LOADGEN:-local-only-loadgen-caller-token}

.PHONY: up down reset demo stack stack-down observe profile kind kind-down migrate check-migrations check-queries seed changefeeds event-shapes check-events sql proto test test-ruby test-python test-web test-browser test-woocommerce test-sdks test-observability perf ramp fuzz soak kill-drill fraud-drill copies copies-drill copies-down torture torture-mistakes prove restore-drill move-up move-drill move-kills move-down cells-up cells-specs cells-break cells-busy cells-down regions regions-drill regions-speed regions-torture regions-down feature-drill permissions everything-drill mesh-drill mesh-kill-drill login-drill login-cluster-drill queue-drill lint security tamper-drill engine engine-down engine-simulate engine-mistakes engine-drill engine-bench reports-drill shadow shadow-mistakes lake lake-down test-lake lake-drill lake-logins-drill

up:            ## start local infrastructure and wait until healthy
	$(COMPOSE) up -d --wait

down:          ## stop everything, keep data
	$(COMPOSE) down

stack:         ## build and start every service with the Stripe fake (STRIPE=sandbox for the sandbox)
	$(MAKE) up migrate seed changefeeds event-shapes
	$(STACK) up -d --build --wait
	$(STACK) exec -T orchestrator bin/schedules
	@echo "web http://localhost:3000  edge-api http://localhost:3001  stripe-fake http://localhost:12111"

demo:          ## everything with six months of invented shops and people; open http://localhost:3000/demo
	$(MAKE) up migrate seed changefeeds event-shapes
	$(DEMO) up -d --build --wait
	$(DEMO) exec -T orchestrator bin/schedules
	$(DEMO) up -d --build --wait demo
	@echo "The demo is at http://localhost:3000/demo (the first start takes a few minutes to live through six months)"

observe:       ## make stack, plus dashboards, alerts, logs, traces and profiles (observability/)
	$(MAKE) stack OBSERVE=1
	@echo "grafana http://localhost:3030  prometheus http://localhost:9090  alertmanager http://localhost:9093"

profile:       ## which code and which queries used the processor lately (needs make observe), ARGS="--service core"
	@observability/profile.py $(ARGS)

stack-down:    ## stop every service, keep data
	$(STACK) down --remove-orphans

kind:          ## the same stack on a local kind cluster (deploy/k8s)
	deploy/k8s/scripts/up-kind.sh

kind-down:     ## delete the kind cluster
	kind delete cluster --name jwallet

reset:         ## stop everything and delete all data
	$(COMPOSE) down -v

migrate:       ## apply pending SQL migrations
	db/migrate.sh migrations

check-migrations: ## can every migration run on a live system, and run again after an interruption? (3 min)
	db/check.sh

tamper-drill:  ## change the past of our own books in ten ways, and see who notices (3 min)
	test/ledger_log/attack.sh

reports-drill: ## kill the feed, ClickHouse and Kafka while payments run, and judge every report (3 min)
	test/reports/drill.sh

check-queries: ## does any query read a whole table that keeps growing? (5 min)
	db/check_queries.sh

seed:          ## apply pending seed files
	db/migrate.sh seeds

changefeeds:   ## start the CockroachDB -> Kafka changefeeds that are not there yet
	db/changefeeds.sh

event-shapes:  ## tell the schema registry the shape of every event; refuses one that would break a reader
	$(COMPOSE) run --rm -T event-shapes

check-events:  ## would the events of this branch break anyone who reads those of main? (1 min)
	test/events/check.sh

sql:           ## open a SQL shell as root
	$(COMPOSE) exec cockroach ./cockroach sql --insecure -d jwallet

proto:         ## lint protos and regenerate the committed Ruby code
	cd proto && buf lint && buf format --diff --exit-code
	proto/generate.sh

permissions:   ## write docs/permissions.md from the rules for who may do what
	cd ruby/gems/jwallet-policy && bundle install --quiet && bundle exec bin/policy page > page.tmp && mv page.tmp ../../../docs/permissions.md

test: test-ruby test-python test-web test-observability test-sdks

test-ruby:
	@for d in ruby/gems/jwallet-shared ruby/gems/jwallet-telemetry ruby/gems/jwallet-policy ruby/gems/jwallet-ops ruby/core ruby/orchestrator ruby/stripe_bridge ruby/edge_api ruby/webhook_dispatcher ruby/mailer ruby/demo; do \
		echo "== $$d"; (cd $$d && bundle install --quiet && bundle exec rspec) || exit 1; done

test-python:
	cd python && uv sync && uv run pytest
	cd python/fraud_watch && uv run pytest
	cd python/lake && uv run pytest

test-browser:  ## the main journeys in a real browser (needs `make demo` running)
	cd web && npm ci && npx playwright install chromium && npm run test:e2e

test-woocommerce: ## the plugin inside a real WooCommerce shop, alone and paid through `make demo` (needs it running)
	integrations/woocommerce/test/shop.sh up
	integrations/woocommerce/test/shop.sh wp eval-file /test/plugin_test.php
	cd web && WOOCOMMERCE_URL=http://127.0.0.1:8088 npx playwright test --project=woocommerce
	integrations/woocommerce/test/shop.sh down

test-web:
	cd web && npm ci && npm run lint && npm test && npm run build

test-sdks:     ## generated types up to date, then each client library's and the sample shop's checks
	ruby sdks/generate.rb --check
	cd sdks/typescript && npm ci && npm run typecheck && npm test
	cd sdks/python && uv run ruff check . && uv run ruff format --check . && uv run mypy && uv run pytest
	cd sdks/ruby && bundle install --quiet && bundle exec rspec
	cd examples/shop && npm ci && npm run typecheck && npm test

test-observability: ## alert rules, their tests, dashboards and runbook links
	observability/check.sh

perf:          ## time every journey against test/load/targets.json (needs the stack, with RATE_LIMIT_PER_SECOND raised)
	cd python && $(LOADGEN) uv run jwallet-loadgen check --targets ../test/load/targets.json

ramp:          ## more and more traffic: the highest load, what runs out first, and what happens past it (needs the stack, as perf)
	cd python && $(LOADGEN) uv run jwallet-loadgen ramp

fuzz:          ## try to make the ledger wrong by a cent, for 45 seconds (SEED=n repeats a run)
	cd python && $(LOADGEN) uv run jwallet-loadgen fuzz --seeds "$(SEED)"

soak:          ## everyday traffic for MINUTES (30): speed, memory and lost payments
	cd python && $(LOADGEN) uv run jwallet-loadgen steady --rate 30 --duration $$(( $(or $(MINUTES),30) * 60 )) \
		--threads 300 --watch $${STRESS_LOG_DIR:-/tmp/stress}

kill-drill:    ## kill core, edge, Redis and the database while payments run
	$(LOADGEN) test/recovery/kill_drill.sh

fraud-drill:   ## kill Flink and Kafka while hidden thieves are at work, and count who is found (2 min)
	docker build -t jwallet/fraud-watch:dev -f deploy/docker/Dockerfile.fraud-watch .
	cd python/fraud_watch && uv run python ../../test/fraud_watch/drill.py

lake:          ## the data lake beside a running stack or demo: all of history in files that Spark can ask (python/lake/README.md)
	$(LAKE) up -d --build --wait --no-deps lake-storage lake

lake-down:     ## take the lake away again, with its files
	-$(LAKE) stop lake
	$(LAKE) run --rm --no-deps lake jwallet-lake start-over
	$(LAKE) run --rm --no-deps lake jwallet-lake stop
	$(LAKE) rm -sfv lake lake-storage
	-docker volume rm jwallet_lake-data

test-lake:     ## the lake against a real database and storage: loads that die, lost feeds, customers who left (3 min)
	test/lake/run.sh

lake-drill:    ## kill the lake, its storage and its feeds while shops sell, then compare every row (2 min)
	test/lake/run.sh drill

lake-logins-drill: ## the lake with database logins from a real Vault that end after 45 seconds (4 min)
	test/lake/run.sh logins

copies:        ## three database servers and two copies of each service, beside the usual database (replaces the running services)
	test/recovery/copies_drill.sh up

copies-drill:  ## take the copies away one at a time under load, and measure what people notice (needs make copies)
	test/recovery/copies_drill.sh run

torture:       ## break databases, core, the network and clocks at random while money moves, and judge what every client saw (needs make copies; SEED=1,2 DURATION=120; RUSH=1 for many payments at once)
	test/recovery/copies_drill.sh torture

torture-mistakes: ## put known mistakes into core, one at a time, and check that torture notices (needs make copies)
	test/recovery/copies_drill.sh mistakes

engine:        ## our own ledger engine beside the running stack, compared with the ledger every second (docs/architecture/0029)
	$(ENGINE) up -d --build engine engine-copy engine-mirror
	$(ENGINE) logs -f engine-mirror

engine-down:   ## stop the engine and forget its files; the ledger does not notice
	$(ENGINE) rm -sfv engine engine-copy engine-mirror
	docker volume rm -f jwallet_engine jwallet_engine-copy

engine-simulate: ## try to break the engine in made-up worlds, for MINUTES (1); SEED=n STORY=1 tells one of them
	cd python && uv run jwallet-engine simulate $(if $(STORY),--seed $(or $(SEED),1) --story,--seed $(or $(SEED),1) --minutes $(or $(MINUTES),1))

engine-mistakes: ## put known mistakes into the engine and see whether the simulator notices
	cd python && uv run jwallet-engine simulate --mistakes

engine-drill:  ## kill the real engine again and again on a real disk, for SECONDS (30)
	cd python && uv run jwallet-engine drill --seconds $(or $(SECONDS),30)

engine-bench:  ## how many payments a second the engine takes on this machine
	python/packages/jwallet_engine/bench.sh

shadow:        ## build core and try it on what the running one is asked, comparing every answer (TRAFFIC=1 for made-up customers)
	deploy/shadow/gate.sh keep
	docker build --quiet --tag jwallet/core:new --build-arg SERVICE=core --file deploy/docker/Dockerfile.ruby .
	SHADOW_TRAFFIC=$(TRAFFIC) deploy/shadow/gate.sh jwallet/core:new

shadow-mistakes: ## put known mistakes into a new core, one at a time, and count how many a trial notices (KEPT=folder, see test/shadow/README.md)
	test/shadow/mistakes.py $(KEPT) $$(cat $(KEPT)/image)

prove:         ## check the models of the money rules in every state they can reach, then break them on purpose (1 min; needs Java)
	proofs/check.py

copies-down:   ## stop the copies and delete their database
	test/recovery/copies_drill.sh down

queue-drill:   ## on Kubernetes with components/autoscale: a rush of sales with one worker of each, then with as many as it needs (10 min)
	test/recovery/queue_drill.sh compare

everything-drill: ## on a cluster with overlays/k3s-everything: kill every part while customers pay, then compare every copy of the books (15 min)
	test/recovery/everything_drill.sh

mesh-drill:    ## on Kubernetes: try every connection between services, and listen for anything readable (2 min)
	python3 test/mesh/drill.py

login-drill:   ## database logins that last 12 seconds: replaced, forged, cut off, and Vault gone (2 min)
	test/vault/run.sh

login-cluster-drill: ## on Kubernetes: kill Vault and end the logins it gave away while people pay (3 min)
	test/vault/cluster_drill.sh

mesh-kill-drill: ## on Kubernetes: break the mesh while people pay (2 min)
	test/mesh/kill_drill.sh

restore-drill: ## lose the database while payments run, and restore it from its backups
	$(LOADGEN) test/recovery/restore_drill.sh

move-up:       ## two database clusters in memory, to move a shop between (test/move/README.md)
	test/move/run.sh up

move-drill:    ## move a busy shop between them, there and back, while customers pay it (needs make move-up)
	test/move/run.sh calm

move-kills:    ## the same while the mover is killed at every step, and core now and then (needs make move-up)
	test/move/run.sh kills

feature-drill: ## measure how fast a feature switch works, and break the fast way of paying to see it turn itself off (1 min)
	test/features/run.sh

move-down:     ## delete the two clusters
	test/move/run.sh down

cells-up:      ## three cells of jwallet, each with a database of its own (test/cells/README.md)
	test/cells/run.sh up

cells-specs:   ## the specs that need several cells (needs make cells-up)
	test/cells/run.sh specs

cells-break:   ## break one cell in three ways: do customers of the others notice? (needs make cells-up)
	test/cells/run.sh break

cells-busy:    ## overload one cell: do shops leave it by themselves? (needs make cells-up)
	test/cells/run.sh busy

cells-down:    ## delete the three databases
	test/cells/run.sh down

regions:       ## one database over three simulated regions, and a copy of core in each (test/regions/README.md)
	test/regions/run.sh up

regions-drill: ## lose each region, and two at once, while customers pay (needs make regions)
	test/regions/run.sh lose

regions-speed: ## what being ready to lose a region costs a payment (needs make regions)
	test/regions/run.sh speed

regions-torture: ## break regions, the cables between them and clocks at random, and judge every answer (needs make regions; SEED=1,2 DURATION=120)
	test/regions/run.sh torture

regions-down:  ## stop the regions and delete their database
	test/regions/run.sh down

lint:
	cd ruby && bundle exec rubocop . ../sdks
	cd python && uv run ruff check . && uv run ruff format --check .
	cd python/fraud_watch && uv run ruff check . && uv run ruff format --check .
	cd python/lake && uv run ruff check . && uv run ruff format --check . && uv run ruff check --config pyproject.toml ../../test/lake
	cd web && npm run lint

security:      ## known holes in dependencies, and secrets in git history
	test/security/scan.sh
