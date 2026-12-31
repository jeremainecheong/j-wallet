#!/usr/bin/env bash
# Would the event shapes in this checkout break anyone who reads the ones on main? Asks a schema
# registry of its own, and first makes sure that registry refuses what it should. Needs Docker.
#   BASE=<commit>   compare with this instead of where the branch left origin/main
set -euo pipefail
cd "$(dirname "$0")/../.."

shapes=ruby/gems/jwallet-shared/events
base="${BASE:-$(git merge-base HEAD origin/main)}"
image="$(sed -n 's|^ *image: \(apicurio/.*\)|\1|p' deploy/compose/docker-compose.yml)"
ruby="ruby:$(cat .ruby-version)-slim"
name="event-shapes-$$"
old="$(mktemp -d)"
trap 'docker rm -f "${name}" >/dev/null 2>&1 || true; rm -rf "${old}"' EXIT

mkdir -p "${old}/${shapes}"
if git cat-file -e "${base}:${shapes}" 2>/dev/null; then git archive "${base}" "${shapes}" | tar -x -C "${old}"; fi

# Its memory is its only storage. The others share its network, so no port is needed.
docker run -d --name "${name}" "${image}" >/dev/null
with_registry() {
  docker run --rm --network "container:${name}" -v "${PWD}/ruby/gems/jwallet-shared:/shared:ro" -v "${old}/${shapes}:/old:ro" \
    -e SCHEMA_REGISTRY_URL=http://localhost:8080/apis/ccompat/v7 -e SCHEMA_REGISTRY_WAIT=120 "$@"
}
with_registry "${ruby}" /shared/bin/event-registry check /old
# On the host's network, because a proxy may only be reachable there.
docker run --rm --network host -v jwallet-event-check-gems:/gems -e GEM_HOME=/gems -e HTTPS_PROXY \
  ${BUNDLE_SSL_CA_CERT:+-v "${BUNDLE_SSL_CA_CERT}:/ca.crt:ro" -e SSL_CERT_FILE=/ca.crt} "${ruby}" \
  gem install --silent --no-document --conservative rspec
with_registry -v jwallet-event-check-gems:/gems -e GEM_HOME=/gems -w /shared "${ruby}" \
  /gems/bin/rspec -I lib spec/registry_spec.rb
