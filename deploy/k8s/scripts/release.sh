#!/usr/bin/env bash
# Releases one version of the whole stack, keeps a record of it, and puts the
# previous version back if the new one does not come up.
#
#   release.sh deploy <overlay> <tag>   images jwallet/*:<tag> must be on the node
#   release.sh rollback [tag]           default: the release before the live one
#   release.sh list
#
# Order of a deploy: data stores, backup (when migrations are pending and
# backups are set up), migrations, services one at a time with the old pod kept
# until the new one is ready, Temporal schedules. Migrations are never undone,
# so each must also work with the version before it (db/README.md).
#
# Public overlays also need PUBLIC_HOST and ACME_EMAIL.
source "$(dirname "$0")/lib.sh"
here="$(cd "$(dirname "$0")" && pwd)"
KEEP="${KEEP_RELEASES:-3}"
TIMEOUT="${ROLLOUT_TIMEOUT:-300s}"

releases() { # oldest first: tag and time
  kc get configmap -l jwallet.dev/release --sort-by=.metadata.creationTimestamp \
    -o jsonpath='{range .items[*]}{.metadata.labels.jwallet\.dev/release}{"\t"}{.metadata.creationTimestamp}{"\n"}{end}'
}
live_tag() { kc get configmap jwallet-live -o jsonpath='{.data.tag}' 2>/dev/null || true; }
set_live() {
  kc create configmap jwallet-live --from-literal=tag="$1" --dry-run=client -o yaml | kc apply -f - >/dev/null
}
manifest_of() { kc get configmap "release-$1" -o jsonpath='{.binaryData.manifest\.gz}' | base64 -d | gunzip; }

render() {
  local overlay="$1" tag="$2" out
  out="$("${KUBECTL[@]}" kustomize "${K8S_DIR}/overlays/${overlay}")"
  if grep -q 'jwallet\.example\.com' <<<"${out}"; then
    [[ "${PUBLIC_HOST:-}" =~ ^[a-z0-9.-]+$ ]] || { echo "set PUBLIC_HOST to the site's host name" >&2; return 1; }
    [[ "${ACME_EMAIL:-}" =~ ^[^@[:space:]/]+@[^@[:space:]/]+$ ]] || { echo "set ACME_EMAIL (certificate expiry notices)" >&2; return 1; }
  fi
  sed -E -e "s#(image: jwallet/[a-z-]+):dev\$#\1:${tag}#" \
    -e "s#jwallet\.example\.com#${PUBLIC_HOST:-}#g" -e "s#acme@example\.com#${ACME_EMAIL:-}#g" <<<"${out}"
}

# Rolling back puts old code on the new schema, so refuse migrations that take
# away something the old code may use, unless the caller says it is fine.
check_reversible() { # newline-separated files
  [[ -n "$1" ]] || return 0
  local files
  mapfile -t files <<<"$1"
  python3 "${REPO_ROOT}/db/check.py" --breaking "${files[@]}" && return
  [[ -n "${ALLOW_BREAKING:-}" ]] && return
  echo "split the change over two releases (db/README.md), or set ALLOW_BREAKING=1" >&2
  exit 1
}

# One service at a time: starting them all together keeps the processors busy, and customers wait
# (test/recovery/release_drill.sh: 69 of 12,525 requests had to be sent again, and some took 5 seconds).
roll_services() { # manifest file
  local d service
  "${KUBECTL[@]}" apply -l jwallet.dev/tier=app -f <(documents "$1" others) >/dev/null || return 1
  if [[ -z "$(live_tag)" ]]; then # nobody to disturb yet
    "${KUBECTL[@]}" apply -l jwallet.dev/tier=app -f "$1" >/dev/null || return 1
  fi
  for d in $("${KUBECTL[@]}" apply -l jwallet.dev/tier=app -f <(documents "$1" deployments) --dry-run=client -o name); do
    service="${d#*/}"
    "${KUBECTL[@]}" apply -l "jwallet.dev/tier=app,app.kubernetes.io/name=${service}" \
      -f <(documents "$1" deployments) >/dev/null || return 1
    kc rollout status "${d}" --timeout="${TIMEOUT}" || return 1
  done
}
documents() { # manifest file, "deployments" or "others"
  awk -v want="$2" 'BEGIN { RS = "---\n"; ORS = "---\n" }
    (/(^|\n)kind: Deployment\n/ ? "deployments" : "others") == want' "$1"
}

of_kind() { awk -v kinds="$2" 'BEGIN { RS = ORS = "---\n" } $0 ~ "(^|\n)kind: (" kinds ")\n"' "$1"; } # manifest file, kinds
not_of_kind() { awk -v kinds="$2" 'BEGIN { RS = ORS = "---\n" } $0 !~ "(^|\n)kind: (" kinds ")\n"' "$1"; }

# A release from before the mesh has no identities to show, so its rules must go first.
leave_mesh() {
  kc delete authorizationpolicy,peerauthentication --all >/dev/null 2>&1 || true
  "${KUBECTL[@]}" label namespace "${NAMESPACE}" istio.io/dataplane-mode- >/dev/null
}

rollback_to() {
  local tag="$1" file
  file="$(mktemp)"
  manifest_of "${tag}" >"${file}"
  [[ -s "${file}" ]] || { echo "no record of release ${tag}" >&2; return 1; }
  uses_mesh "${file}" || leave_mesh
  roll_services "${file}" && set_live "${tag}"
  local status=$?
  rm -f "${file}"
  return "${status}"
}

deploy() {
  local overlay="${1:?overlay}" tag="${2:?tag}" previous file sts pending gateway joining=""
  [[ "${tag}" =~ ^[a-z0-9][a-z0-9.-]{0,50}$ && "${tag}" != dev ]] || { echo "bad tag ${tag}" >&2; exit 1; }
  previous="$(live_tag)"
  file="$(mktemp)"
  trap 'rm -f "${file:-}"' EXIT
  render "${overlay}" "${tag}" >"${file}"
  check_keda "${file}"

  # The first release in the mesh: services already running have no identity of their own yet, so the
  # rules that ask for one wait until every service is replaced.
  if uses_mesh "${file}"; then
    echo "== mesh"
    "${here}/mesh.sh" install
    [[ -z "${previous}" ]] || kc get authorizationpolicy nobody-by-default >/dev/null 2>&1 || joining=1
  fi

  echo "== data stores"
  ensure_namespace
  if [[ -n "${joining}" ]]; then
    "${KUBECTL[@]}" apply -f <(of_kind "${file}" NetworkPolicy) >/dev/null
    "${KUBECTL[@]}" apply -l 'jwallet.dev/tier!=app' -f <(not_of_kind "${file}" 'AuthorizationPolicy|PeerAuthentication') >/dev/null
  else
    "${KUBECTL[@]}" apply -l 'jwallet.dev/tier!=app' -f "${file}" >/dev/null
  fi
  for sts in cockroach kafka temporal-postgres; do kc rollout status "statefulset/${sts}" --timeout=600s; done
  kc wait deployment -l jwallet.dev/tier=infra --for=condition=Available --timeout=600s >/dev/null
  # components/waypoint: the services are pointed at it with the services themselves, further down. If it were not
  # answering by then, calls would fail until it does.
  for gateway in $(of_kind "${file}" Gateway | sed -n 's/^  name: //p'); do
    kc wait "gateway/${gateway}" --for=condition=Programmed --timeout=120s >/dev/null
    kc rollout status "deployment/${gateway}" --timeout=120s
  done

  pending="$(PENDING_ONLY=1 "${here}/migrate.sh")"
  if [[ -n "${pending}" ]]; then
    # On a first deploy there is no earlier version to break.
    [[ -z "${previous}" ]] || check_reversible "${pending}"
    echo "== migrations: $(wc -l <<<"${pending}") pending"
    if [[ -n "${previous}" && -n "${BACKUP_URI:-}" ]]; then "${here}/backup.sh" now; fi
  fi
  "${here}/migrate.sh"

  echo "== services at ${tag}"
  if ! roll_services "${file}"; then
    kc get pods -o wide >&2 || true
    if [[ -n "${previous}" ]]; then
      echo "release ${tag} did not come up; putting ${previous} back" >&2
      if rollback_to "${previous}"; then
        echo "${previous} is live again; ${tag} was not released" >&2
      else
        echo "putting ${previous} back also failed; look at the pods above" >&2
      fi
    fi
    exit 1
  fi
  kc exec deployment/orchestrator -- bin/schedules
  if [[ -n "${joining}" ]]; then
    "${KUBECTL[@]}" apply -f <(of_kind "${file}" 'AuthorizationPolicy|PeerAuthentication') >/dev/null
  fi

  gzip -9c "${file}" >"${file}.gz"
  kc create configmap "release-${tag}" --from-file=manifest.gz="${file}.gz" --dry-run=client -o yaml | kc replace --force -f - >/dev/null
  rm -f "${file}.gz"
  kc label configmap "release-${tag}" "jwallet.dev/release=${tag}" >/dev/null
  set_live "${tag}"
  releases | awk -v keep="${KEEP}" '{ tag[NR] = $1 } END { for (i = 1; i <= NR - keep; i++) print tag[i] }' | while read -r old; do
    kc delete configmap "release-${old}" >/dev/null
  done
  echo "live: ${tag}"
}

rollback() {
  local tag="${1:-}" live
  live="$(live_tag)"
  if [[ -z "${tag}" ]]; then
    tag="$(releases | cut -f1 | grep -B1 -Fx -- "${live}" | head -n 1)"
    [[ -n "${tag}" && "${tag}" != "${live}" ]] || { echo "no release before ${live:-none}" >&2; exit 1; }
  fi
  echo "== ${live} -> ${tag}"
  rollback_to "${tag}"
  echo "live: ${tag}"
}

case "${1:-}" in
  deploy) shift; deploy "$@" ;;
  rollback) shift; rollback "$@" ;;
  list)
    live="$(live_tag)"
    releases | while IFS=$'\t' read -r tag at; do
      printf '%s %s  %s\n' "$([[ "${tag}" == "${live}" ]] && echo '*' || echo ' ')" "${at}" "${tag}"
    done
    ;;
  *) sed -n '2,/^source/p' "$0" | sed -e '/^source/d' -e 's/^# \{0,1\}//'; exit 1 ;;
esac
