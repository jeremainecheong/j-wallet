#!/usr/bin/env bash
# Builds the jwallet/<role>:<TAG> images the manifests use, for every role
# whose code exists. Usage: build-images.sh [image ...]   (default: all but
# fraud-watch and lake, which only the components of that name need)
#   PLATFORM=linux/arm64  build for another architecture (default: the host's)
#   TAG=dev               image tag (default dev, which the manifests use)
#   STRIPE_PUBLISHABLE_KEY=pk_test_...  shows Stripe's card form in checkout
#   PRUNE_BUILD_CACHE=1   drop the build cache after each image (small CI disks)
# Prints the built image names, one per line, on stdout.
source "$(dirname "$0")/lib.sh"
TAG="${TAG:-dev}"

# image -> "dockerfile|build-arg|source that must exist"
declare -A IMAGES=(
  [core]="Dockerfile.ruby|SERVICE=core|ruby/core/Gemfile"
  [orchestrator]="Dockerfile.ruby|SERVICE=orchestrator|ruby/orchestrator/Gemfile"
  [stripe-bridge]="Dockerfile.ruby|SERVICE=stripe_bridge|ruby/stripe_bridge/Gemfile"
  [edge-api]="Dockerfile.ruby|SERVICE=edge_api|ruby/edge_api/Gemfile"
  [webhook-dispatcher]="Dockerfile.ruby|SERVICE=webhook_dispatcher|ruby/webhook_dispatcher/Gemfile"
  [mailer]="Dockerfile.ruby|SERVICE=mailer|ruby/mailer/Gemfile"
  [python]="Dockerfile.python||python/pyproject.toml"
  [fraud-watch]="Dockerfile.fraud-watch||python/fraud_watch/pyproject.toml"
  [lake]="Dockerfile.lake||python/lake/pyproject.toml"
  [web]="Dockerfile.web||web/package.json"
)

wanted=("$@")
[[ ${#wanted[@]} -eq 0 ]] && wanted=(core orchestrator stripe-bridge edge-api webhook-dispatcher mailer python web)

for name in "${wanted[@]}"; do
  name="${name#jwallet/}"; name="${name%%:*}"
  spec="${IMAGES[$name]:-}"
  [[ -n "${spec}" ]] || { echo "unknown image ${name}" >&2; exit 1; }
  IFS='|' read -r dockerfile arg source <<<"${spec}"
  if [[ ! -e "${REPO_ROOT}/${source}" ]]; then
    echo "skip jwallet/${name}: ${source} does not exist yet" >&2
    continue
  fi
  extra=()
  [[ "${name}" == web && -n "${STRIPE_PUBLISHABLE_KEY:-}" ]] &&
    extra=(--build-arg "NEXT_PUBLIC_STRIPE_PUBLISHABLE_KEY=${STRIPE_PUBLISHABLE_KEY}")
  echo "building jwallet/${name}:${TAG}" >&2
  docker build "${REPO_ROOT}" -f "${REPO_ROOT}/deploy/docker/${dockerfile}" -t "jwallet/${name}:${TAG}" \
    ${arg:+--build-arg "${arg}"} ${PLATFORM:+--platform "${PLATFORM}"} ${extra[@]+"${extra[@]}"} >&2
  [[ "${PRUNE_BUILD_CACHE:-}" == "1" ]] && docker builder prune -af >/dev/null
  echo "jwallet/${name}:${TAG}"
done
