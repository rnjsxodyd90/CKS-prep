#!/usr/bin/env bash
# Create or delete the practice cluster: cluster.sh up | down | recreate
set -euo pipefail
. "$(dirname "$0")/lib.sh"
need docker kind kubectl

up() {
  if kind get clusters 2>/dev/null | grep -qx cks-prep; then
    info "Cluster cks-prep already exists"
    return
  fi
  kind create cluster --config "$ROOT/scripts/kind.yaml" --wait 120s
  # Untouched copies, so that setup.sh can reset the cluster.
  on "$CP" "cp $APISERVER /root/kube-apiserver.orig.yaml"
  on "$NODE" "cp $KUBELET /root/kubelet.orig.yaml"
  info "Installing vi on the nodes"
  local node
  for node in "$CP" "$NODE"; do
    on "$node" "apt-get -qq update && apt-get -qq install -y vim-tiny" >/dev/null 2>&1 ||
      info "Could not install vi on $node, edit files with docker cp instead"
  done
  info "Ready. Context: $CTX"
}

case "${1:-}" in
  up) up ;;
  down) kind delete cluster --name cks-prep ;;
  recreate) kind delete cluster --name cks-prep; up ;;
  *) die "usage: cluster.sh up | down | recreate" ;;
esac
