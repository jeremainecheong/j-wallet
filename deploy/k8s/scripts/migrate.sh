#!/usr/bin/env bash
# Applies migrations, seeds and changefeeds inside cockroach-0, reusing
# db/migrate.sh. Safe to run any number of times.
#   PENDING_ONLY=1  only print the migration files not applied yet
source "$(dirname "$0")/lib.sh"
kc rollout status statefulset/cockroach --timeout=300s >&2
export COCKROACH_EXEC="${KUBECTL[*]} -n ${NAMESPACE} exec -i cockroach-0 -c cockroach --"
COCKROACH_SECURITY="$(database_flags)"
export COCKROACH_SECURITY
"${REPO_ROOT}/db/migrate.sh" migrations
[[ -z "${PENDING_ONLY:-}" ]] || exit 0
"${REPO_ROOT}/db/migrate.sh" seeds
"$(dirname "$0")/topics.sh"
"${REPO_ROOT}/db/changefeeds.sh"

# The shape of every event, for whoever reads them (ADR 0026). Stops a release that would break one.
if [[ -n "$(kc get deployment schema-registry --ignore-not-found -o name)" ]]; then
  tar -C "${REPO_ROOT}/ruby/gems/jwallet-shared" -cz bin lib events \
    | kc run "event-shapes-${RANDOM}" --rm -i --quiet --restart=Never --image="ruby:$(cat "${REPO_ROOT}/.ruby-version")-slim" \
      --overrides='{"spec":{"serviceAccountName":"event-shapes"}}' \
      --env=SCHEMA_REGISTRY_URL=http://schema-registry:8080/apis/ccompat/v7 --env=SCHEMA_REGISTRY_WAIT=180 \
      -- sh -c 'mkdir /tmp/shared && cd /tmp/shared && tar -xz && ruby bin/event-registry publish'
fi
