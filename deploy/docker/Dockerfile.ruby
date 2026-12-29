# One image per Ruby service: docker build --build-arg SERVICE=core -f deploy/docker/Dockerfile.ruby .
FROM ruby:4.0.10-slim AS build
RUN apt-get update && apt-get install -y --no-install-recommends build-essential libpq-dev libssl-dev git && rm -rf /var/lib/apt/lists/*
ARG SERVICE
WORKDIR /app
# Every Ruby app and gem, because apps use each other as path gems (core
# depends on ../webhook_dispatcher, for example).
COPY ruby/ ./
WORKDIR /app/${SERVICE}
RUN bundle config set --local without test && bundle config set --local path /usr/local/bundle && bundle install

FROM ruby:4.0.10-slim
RUN apt-get update && apt-get install -y --no-install-recommends libpq5 && rm -rf /var/lib/apt/lists/* \
 && useradd --create-home --uid 10001 app
ARG SERVICE
ENV SERVICE=${SERVICE}
COPY --from=build /usr/local/bundle /usr/local/bundle
COPY --from=build --chown=app /app /app
WORKDIR /app/${SERVICE}
USER app
# core: bin/core; orchestrator: bin/worker; stripe_bridge: puma config.ru
CMD ["sh", "-c", "if [ -x bin/core ]; then exec bin/core; elif [ -x bin/worker ]; then exec bin/worker; else exec bundle exec puma -p 4010 config.ru; fi"]
