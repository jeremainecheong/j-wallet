#!/usr/bin/env bash
# Creates or updates the jwallet-stripe Secret from an env file (Stripe sandbox
# keys only). Usage: secrets.sh [ENV_FILE]   (default: .env, else .env.example)
source "$(dirname "$0")/lib.sh"
env_file="${1:-}"
if [[ -z "${env_file}" ]]; then
  env_file="${REPO_ROOT}/.env"
  [[ -f "${env_file}" ]] || env_file="${REPO_ROOT}/.env.example"
fi
if grep -q '^STRIPE_SECRET_KEY=sk_live' "${env_file}"; then
  echo "refusing live Stripe keys: sandbox (sk_test_) only" >&2
  exit 1
fi
"${KUBECTL[@]}" create namespace "${NAMESPACE}" --dry-run=client -o yaml | "${KUBECTL[@]}" apply -f - >/dev/null
grep -E '^STRIPE_[A-Z_]+=' "${env_file}" > "${TMPDIR:-/tmp}/jwallet-stripe.env"
kc create secret generic jwallet-stripe --from-env-file="${TMPDIR:-/tmp}/jwallet-stripe.env" \
  --dry-run=client -o yaml | kc apply -f -
rm -f "${TMPDIR:-/tmp}/jwallet-stripe.env"
echo "jwallet-stripe secret set from ${env_file}"
