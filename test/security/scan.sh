#!/usr/bin/env bash
# Looks for known holes in every dependency we lock, and for secrets anywhere
# in git history. Usage: make security
#   Needs git, ruby, npm, uv and curl. Downloads the Ruby advisory list and
#   gitleaks into CACHE (default ~/.cache/jwallet-security).
#   BUNDLE_AUDIT=...   how to run bundler-audit (default: install the gem)
# The four scans run at once. Exits 1 if any finds something or cannot run.
set -uo pipefail
cd "$(dirname "$0")/../.."
CACHE="${CACHE:-${HOME}/.cache/jwallet-security}"
out="$(mktemp -d)"
trap 'rm -rf "${out}"' EXIT
mkdir -p "${CACHE}"

GITLEAKS_VERSION=8.30.1
gitleaks_sha() {
  case "$1" in
    linux_x64) echo 551f6fc83ea457d62a0d98237cbad105af8d557003051f41f3e7ca7b3f2470eb ;;
    linux_arm64) echo e4a487ee7ccd7d3a7f7ec08657610aa3606637dab924210b3aee62570fb4b080 ;;
    darwin_x64) echo dfe101a4db2255fc85120ac7f3d25e4342c3c20cf749f2c20a18081af1952709 ;;
    darwin_arm64) echo b40ab0ae55c505963e365f271a8d3846efbc170aa17f2607f13df610a9aeb6a5 ;;
  esac
}

sha256() { if command -v sha256sum >/dev/null; then sha256sum "$1"; else shasum -a 256 "$1"; fi | cut -d' ' -f1; }

secrets() {
  local arch bin tar
  arch="$(uname -s | tr '[:upper:]' '[:lower:]')_$(uname -m | sed 's/x86_64/x64/; s/aarch64/arm64/')"
  bin="${CACHE}/gitleaks-${GITLEAKS_VERSION}"
  if [[ ! -x "${bin}" ]]; then
    tar="${out}/gitleaks.tar.gz"
    curl -fsSL -o "${tar}" \
      "https://github.com/gitleaks/gitleaks/releases/download/v${GITLEAKS_VERSION}/gitleaks_${GITLEAKS_VERSION}_${arch}.tar.gz" || return 1
    [[ "$(sha256 "${tar}")" == "$(gitleaks_sha "${arch}")" ]] || { echo "gitleaks download has the wrong checksum"; return 1; }
    tar -xzf "${tar}" -C "${out}" gitleaks && mv "${out}/gitleaks" "${bin}" || return 1
  fi
  if [[ "$(git rev-parse --is-shallow-repository)" == true ]]; then
    echo "note: a shallow clone, so only recent history is scanned (git fetch --unshallow)"
  fi
  # What is committed, then what is about to be.
  "${bin}" git . --redact --no-banner --no-color -v && "${bin}" git . --pre-commit --redact --no-banner --no-color -v
}

ruby_gems() {
  local db="${CACHE}/ruby-advisory-db" failed=0 lock
  if [[ -d "${db}" ]]; then git -C "${db}" pull -q --ff-only
  else git clone -q --depth 1 https://github.com/rubysec/ruby-advisory-db.git "${db}"; fi || return 1
  if [[ -z "${BUNDLE_AUDIT:-}" ]]; then
    export GEM_HOME="${CACHE}/gems"
    [[ -x "${GEM_HOME}/bin/bundle-audit" ]] || gem install --no-document --silent bundler-audit || return 1
    BUNDLE_AUDIT="${GEM_HOME}/bin/bundle-audit"
  fi
  while read -r lock; do
    echo "${lock}"
    (cd "$(dirname "${lock}")" && ${BUNDLE_AUDIT} check --database "${db}") || failed=1
  done < <(git ls-files '*Gemfile.lock')
  return "${failed}"
}

node_packages() {
  local failed=0 lock
  while read -r lock; do
    echo "${lock}"
    (cd "$(dirname "${lock}")" && npm audit) || failed=1
  done < <(git ls-files '*package-lock.json')
  return "${failed}"
}

python_packages() {
  local failed=0 lock list="${out}/requirements.txt"
  while read -r lock; do
    echo "${lock}"
    (cd "$(dirname "${lock}")" && uv export -q --frozen --all-packages --all-groups --no-emit-workspace -o "${list}" >/dev/null &&
      uvx -q pip-audit --requirement "${list}" --disable-pip --require-hashes) || failed=1
  done < <(git ls-files '*uv.lock')
  return "${failed}"
}

scans=(secrets ruby_gems node_packages python_packages)
pids=()
for scan in "${scans[@]}"; do
  "${scan}" >"${out}/${scan}.log" 2>&1 &
  pids+=($!)
done
status=0
for i in "${!scans[@]}"; do
  if wait "${pids[$i]}"; then echo "ok      ${scans[$i]}"
  else
    status=1
    echo "FAILED  ${scans[$i]}"
    sed 's/^/        /' "${out}/${scans[$i]}.log"
  fi
done
exit "${status}"
