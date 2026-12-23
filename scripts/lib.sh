#!/usr/bin/env bash
# Shared helpers. Works with the Bash 3.2 that ships with macOS.
# shellcheck disable=SC2034

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
CTX=kind-cks-prep
CP=cks-prep-control-plane
NODE=cks-prep-worker
APISERVER=/etc/kubernetes/manifests/kube-apiserver.yaml
KUBELET=/var/lib/kubelet/config.yaml
AGNHOST=registry.k8s.io/e2e-test-images/agnhost:2.53

k() { kubectl --context "$CTX" "$@"; }
on() { local node=$1; shift; docker exec "$node" bash -c "$*"; }
info() { printf '==> %s\n' "$*"; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

need() {
  local tool
  for tool in "$@"; do
    command -v "$tool" >/dev/null 2>&1 || die "$tool is not installed"
  done
}

fresh_namespaces() {
  k delete namespace "$@" --ignore-not-found --wait=true >/dev/null
}

# --- kube-apiserver -------------------------------------------------------

apiserver_args() {
  on "$CP" "cat /proc/[0-9]*/cmdline 2>/dev/null | tr '\\0' '\\n'" 2>/dev/null || true
}

# wait_apiserver with|without <flag>
wait_apiserver() {
  local mode=$1 flag=$2 i found
  for i in $(seq 1 90); do
    found=without
    if apiserver_args | grep -q -- "$flag"; then found=with; fi
    if [ "$found" = "$mode" ] && k get --raw /readyz >/dev/null 2>&1; then
      return 0
    fi
    sleep 2
  done
  die "kube-apiserver did not come back. Read the logs: docker exec $CP sh -c 'tail /var/log/pods/kube-system_kube-apiserver*/*/*.log'"
}

# Apply a JSON patch to the static pod manifest.
patch_apiserver() {
  local tmp
  tmp=$(mktemp -d)
  docker exec "$CP" cat "$APISERVER" >"$tmp/in.yaml"
  kubectl patch --local -f "$tmp/in.yaml" --type=json -p "$1" -o yaml >"$tmp/out.yaml"
  docker exec -i "$CP" bash -c "cat >/root/new.yaml && chmod 600 /root/new.yaml && mv /root/new.yaml $APISERVER" <"$tmp/out.yaml"
  rm -rf "$tmp"
}

reset_apiserver() {
  if on "$CP" "grep -q encryption-provider-config $APISERVER"; then
    die "Secrets in etcd are encrypted, so the API server cannot be reset. Run: bash scripts/cluster.sh recreate"
  fi
  on "$CP" "cmp -s /root/kube-apiserver.orig.yaml $APISERVER" && return 0
  info "Restoring the original kube-apiserver manifest"
  on "$CP" "cp /root/kube-apiserver.orig.yaml /root/new.yaml && mv /root/new.yaml $APISERVER"
  wait_apiserver without '--audit-policy-file\|--authentication-config'
}

# --- scoring --------------------------------------------------------------

SCORE=0 TASKS=0 PASS=0 TOTAL=0

not() { ! "$@"; }
eq() { [ "$1" = "$2" ]; }
has() { printf '%s' "$1" | grep -q -- "$2"; }
jp() { k -n "$1" get "$2" -o jsonpath="$3" 2>/dev/null; }

close_task() {
  [ "$TOTAL" -gt 0 ] || return 0
  SCORE=$((SCORE + 500 * PASS / TOTAL))
  PASS=0 TOTAL=0
}

task() {
  close_task
  TASKS=$((TASKS + 1))
  printf '\nTask %s: %s\n' "$TASKS" "$1"
}

check() {
  local text=$1
  shift
  TOTAL=$((TOTAL + 1))
  if "$@" >/dev/null 2>&1; then
    PASS=$((PASS + 1))
    printf '  [ok]   %s\n' "$text"
  else
    printf '  [miss] %s\n' "$text"
  fi
}

finish() {
  close_task
  local percent=$((SCORE / (TASKS * 5)))
  printf '\nScore: %s%% (pass mark: 67%%)\n' "$percent"
  printf '%s\n' "$percent" >"$WORK/score"
  [ "$percent" -ge 67 ]
}
