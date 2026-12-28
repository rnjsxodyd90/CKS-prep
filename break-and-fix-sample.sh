#!/usr/bin/env bash
# Break and Fix: 32 security labs for CKS. Free sample: labs 6 12. The book has all 32 labs: leanpub.com/breakandfix
# (c) 2026 Taeyong Kwon. You may use and share this free sample unchanged.
#
# Run:  bash break-and-fix-sample.sh
# This only writes the files to a new folder, break-and-fix-sample. It does not start anything.
set -euo pipefail
DIR=break-and-fix-sample
if [ -e "$DIR" ]; then echo "The folder $DIR already exists here. Rename or delete it first." >&2; exit 1; fi
mkdir -p "$DIR/labs" "$DIR/solutions"

cat >"$DIR/README.txt" <<'__END_OF_LAB_FILE__'
Break and Fix: free sample, labs 6 and 12

You need Docker, kind 0.33 or newer, kubectl, jq, openssl and curl.

  bash lab.sh up          create the practice cluster
  bash lab.sh start 6     break the cluster for lab 6
  bash lab.sh check 6     check your fix
  bash lab.sh down        delete the cluster

The tasks and hints are in the free sample PDF: leanpub.com/breakandfix
The folder "solutions" contains the answers. The book has all 32 labs.

(c) 2026 Taeyong Kwon. You may use and share this free sample unchanged.
__END_OF_LAB_FILE__

cat >"$DIR/lab.sh" <<'__END_OF_LAB_FILE__'
#!/usr/bin/env bash
# Break and Fix: run "bash lab.sh help".
set -euo pipefail
ROOT=$(cd "$(dirname "$0")" && pwd)
. "$ROOT/lib.sh"
if [ -e "$ROOT/exam.sh" ]; then
  . "$ROOT/exam.sh"
else # the free sample
  EXAM_DIR=$ROOT/work/exam
  exam() { die "The mock exams are in the book: leanpub.com/breakandfix"; }
fi

usage() {
  cat <<'TXT'
bash lab.sh up            create the practice cluster
bash lab.sh list          show the labs
bash lab.sh start 6       break the cluster for lab 6
bash lab.sh check 6       check your fix
bash lab.sh solve 6       apply the solution of the book
bash lab.sh exam start    begin the mock exam (then: exam next, exam go 5, exam time, exam finish)
bash lab.sh recreate      delete the cluster and create it again
bash lab.sh down          delete the cluster
TXT
}

up() {
  if kind get clusters 2>/dev/null | grep -qx cks-labs; then info "Cluster cks-labs already exists"; return; fi
  kind create cluster --config "$ROOT/kind.yaml" --image "$NODE_IMAGE" --wait 120s
  on "$CP" "mkdir -p /root/orig && cp -p $MANIFESTS/*.yaml /root/orig/"
  on "$NODE" "mkdir -p /root/orig $MANIFESTS && cp -p $KUBELET /root/orig/kubelet.yaml"
  local node
  for node in "$CP" "$NODE"; do
    on "$node" "apt-get -qq update && apt-get -qq install -y vim-tiny" >/dev/null 2>&1 || info "Could not install vi on $node"
  done
  info "Ready. Now run: kubectl config use-context $CTX"
}

load() {
  [ -n "${1:-}" ] || die "Which lab? Example: bash lab.sh start 6"
  local n
  n=$(printf '%02d' "$((10#$1))")
  LAB=$(ls "$ROOT"/labs/"$n"-*.sh 2>/dev/null) || die "There is no lab $1 here. Run: bash lab.sh list"
  WORK=$ROOT/work/$n
  . "$LAB"
}

case "${1:-help}" in
  start | check | solve)
    if [ -z "${EXAM:-}" ] && [ -e "$EXAM_DIR/running" ]; then die "The mock exam is running. Use: bash lab.sh exam next, or: bash lab.sh exam finish"; fi ;;
esac

case "${1:-help}" in
  up) need docker kind kubectl; up ;;
  down) kind delete cluster --name cks-labs; kind delete cluster --name cks-cilium ;;
  exam) need docker kind kubectl jq openssl; shift; exam "$@" ;;
  recreate) kind delete cluster --name cks-labs; kind delete cluster --name cks-cilium; up ;;
  list) for f in "$ROOT"/labs/*.sh; do printf '%s  %s\n' "$(basename "$f" | cut -c1-2)" "$(sed -n 's/^TITLE="\(.*\)"$/\1/p' "$f")"; done ;;
  start)
    need docker kubectl jq openssl
    load "${2:-}"
    if [ "$2" != 28 ] && kind get clusters 2>/dev/null | grep -qx cks-cilium; then
      info "Removing the separate Cilium cluster"
      kind delete cluster --name cks-cilium
    fi
    if on "$CP" "grep -q encryption-provider-config $MANIFESTS/kube-apiserver.yaml"; then
      info "The Secrets are still encrypted by the key rotation lab, so this makes a new cluster"
      kind delete cluster --name cks-labs
      up
    fi
    reset_cluster
    rm -rf "$WORK" && mkdir -p "$WORK"
    info "Breaking things for lab $((10#$2)): $TITLE"
    setup
    info "Ready. Files for this lab: work/$(basename "$WORK")/" ;;
  check)
    load "${2:-}"
    [ -d "$WORK" ] || die "Start the lab first: bash lab.sh start $2"
    printf 'Lab %s: %s\n' "$((10#$2))" "$TITLE"
    set +e
    verify
    printf '%s of %s checks pass\n' "$PASS" "$TOTAL"
    [ "$PASS" = "$TOTAL" ] ;;
  solve)
    load "${2:-}"
    [ -d "$WORK" ] || die "Start the lab first: bash lab.sh start $2"
    . "$ROOT/solutions/$(basename "$LAB")"
    solve ;;
  *) usage ;;
esac
__END_OF_LAB_FILE__

cat >"$DIR/lib.sh" <<'__END_OF_LAB_FILE__'
#!/usr/bin/env bash
# Shared helpers. Works with the Bash 3.2 that ships with macOS.
export LC_ALL=C
CTX=kind-cks-labs
CP=cks-labs-control-plane
NODE=cks-labs-worker
MANIFESTS=/etc/kubernetes/manifests
KUBELET=/var/lib/kubelet/config.yaml
# The labs are tested on this version. Without it, kind uses its own default, which changes with each release.
NODE_IMAGE=kindest/node:v1.37.0@sha256:a1ed56cfb0e7b93589bdf97c8cd566405a265939e3620fc4f5de89adff580ae5
AGNHOST=registry.k8s.io/e2e-test-images/agnhost:2.53
BUSYBOX=registry.k8s.io/e2e-test-images/busybox:1.36.1-1

k() { kubectl --context "$CTX" "$@"; }
on() { local node=$1; shift; docker exec "$node" bash -c "$*"; }
put() { docker exec -i "$1" bash -c "mkdir -p \"\$(dirname $2)\" && cat >$2"; }
info() { printf '==> %s\n' "$*"; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }
need() { local t; for t in "$@"; do command -v "$t" >/dev/null 2>&1 || die "$t is not installed"; done; }

# Everything a lab creates has this label, so the next lab can remove it.
ns() {
  local n i
  for n in "$@"; do
    k create namespace "$n" >/dev/null
    k label namespace "$n" lab=break-and-fix >/dev/null
    # Pods need the ServiceAccount "default", which appears a moment later.
    for i in $(seq 1 30); do k -n "$n" get serviceaccount default >/dev/null 2>&1 && break; sleep 1; done
  done
}
mark() { k label "$@" lab=break-and-fix --overwrite >/dev/null; }
rollout() { k -n "$1" rollout status "deploy/$2" --timeout="${3:-120s}"; }
ready() { k -n "$1" wait --for=condition=Ready pod --all --timeout=180s >/dev/null; }

# --- control plane --------------------------------------------------------

pid_of() { on "$CP" "pgrep -x '${1:0:15}' | head -1" 2>/dev/null || true; }
args_of() { on "$CP" "tr '\\0' '\\n' </proc/\$(pgrep -x '${1:0:15}' | head -1)/cmdline" 2>/dev/null || true; }
api_ready() { k get --raw /readyz >/dev/null 2>&1; }

# wait_restart <component> <old pid>
wait_restart() {
  local i pid
  for i in $(seq 1 100); do
    pid=$(pid_of "$1")
    if [ -n "$pid" ] && [ "$pid" != "$2" ] && api_ready; then sleep 3; api_ready && return 0; fi
    sleep 2
  done
  die "$1 did not come back. Look at: docker exec $CP crictl ps -a"
}

# edit_manifest <component> <shell command that changes the file $f>
edit_manifest() {
  local old
  old=$(pid_of "$1")
  on "$CP" "f=/root/edit.yaml; cp -p $MANIFESTS/$1.yaml \$f; $2; mv \$f $MANIFESTS/$1.yaml"
  [ "${3:-wait}" = nowait ] || wait_restart "$1" "$old"
}

add_flag() { printf "sed -i '/^    - %s\$/a\\    - %s' \$f" "$1" "$2"; }

# mount_dir <name> <directory>: a JSON patch that mounts a directory in the pod
mount_dir() {
  printf '{"op":"add","path":"/spec/containers/0/volumeMounts/-","value":{"name":"%s","mountPath":"%s"}},{"op":"add","path":"/spec/volumes/-","value":{"name":"%s","hostPath":{"path":"%s","type":"DirectoryOrCreate"}}}' "$1" "$2" "$1" "$2"
}
flag_patch() { printf '{"op":"add","path":"/spec/containers/0/command/-","value":"%s"}' "$1"; }

# patch_apiserver <JSON patch>
patch_apiserver() {
  local old
  old=$(pid_of kube-apiserver)
  docker exec "$CP" cat "$MANIFESTS/kube-apiserver.yaml" >"$WORK/.in.yaml"
  kubectl patch --local -f "$WORK/.in.yaml" --type=json -p "$1" -o yaml >"$WORK/.out.yaml"
  docker exec -i "$CP" bash -c "cat >/root/edit.yaml && chmod 600 /root/edit.yaml && mv /root/edit.yaml $MANIFESTS/kube-apiserver.yaml" <"$WORK/.out.yaml"
  rm -f "$WORK/.in.yaml" "$WORK/.out.yaml"
  wait_restart kube-apiserver "$old"
}

restart_apiserver() {
  local old
  old=$(pid_of kube-apiserver)
  on "$CP" 'crictl stop $(crictl ps --name kube-apiserver -q)' >/dev/null
  wait_restart kube-apiserver "$old"
}

etcd() {
  k -n kube-system exec "etcd-$CP" -- etcdctl --endpoints=https://127.0.0.1:2379 \
    --cacert=/etc/kubernetes/pki/etcd/ca.crt --cert=/etc/kubernetes/pki/etcd/server.crt \
    --key=/etc/kubernetes/pki/etcd/server.key "$@"
}

# --- reset ----------------------------------------------------------------

reset_cluster() {
  local c old
  info "Cleaning up the previous lab"
  # Backup copies in this directory would run as static pods too.
  on "$CP" "cd $MANIFESTS && for f in *; do [ -e /root/orig/\$f ] || rm -f \$f; done"
  for c in kube-apiserver kube-controller-manager kube-scheduler; do
    if ! on "$CP" "cmp -s /root/orig/$c.yaml $MANIFESTS/$c.yaml"; then
      old=$(pid_of "$c")
      on "$CP" "cp -p /root/orig/$c.yaml /root/edit.yaml && mv /root/edit.yaml $MANIFESTS/$c.yaml"
      wait_restart "$c" "$old"
    fi
  done
  api_ready || die "The API server is not ready. Run: bash lab.sh recreate"
  on "$CP" "rm -rf /etc/kubernetes/audit /etc/kubernetes/admission /etc/kubernetes/enc /var/log/kubernetes
    chmod 700 /var/lib/etcd; chmod 600 $MANIFESTS/*.yaml /etc/kubernetes/scheduler.conf
    systemctl stop fake-metadata 2>/dev/null; ip addr del 169.254.169.254/32 dev eth0 2>/dev/null; true"
  on "$NODE" "ip route del 169.254.169.254/32 2>/dev/null
    sed -i '/^sysupd:/d' /etc/passwd /etc/shadow; rm -rf /usr/local/lib/.cache $MANIFESTS/kube-dns-helper.yaml
    cmp -s /root/orig/kubelet.yaml $KUBELET || { cp /root/orig/kubelet.yaml $KUBELET; systemctl restart kubelet; }"
  on "$NODE" "systemctl disable --now rpcbind.socket rpcbind.service >/dev/null 2>&1; true"
  if k get namespace istio-system >/dev/null 2>&1; then
    istioctl_path=$(ls "$ROOT"/work/tools/istioctl 2>/dev/null || true)
    [ -n "$istioctl_path" ] && "$istioctl_path" --context "$CTX" uninstall --purge -y >/dev/null 2>&1 || true
    k delete namespace istio-system --wait=true >/dev/null
  fi
  k delete namespace -l lab=break-and-fix --wait=true >/dev/null
  k delete clusterrole,clusterrolebinding,certificatesigningrequest,validatingadmissionpolicy,validatingadmissionpolicybinding \
    -l lab=break-and-fix >/dev/null
  k delete runtimeclass -l lab=break-and-fix >/dev/null
  if [ "$(k get svc kubernetes -o jsonpath='{.spec.type}')" = NodePort ]; then
    k delete svc kubernetes >/dev/null; sleep 12
  fi
  k wait --for=condition=Ready node --all --timeout=90s >/dev/null
  controllers_ready
}

# After a restart, the scheduler and the controller manager first wait for their
# lease. Without them, new pods stay Pending. A lease that changes is alive.
controllers_ready() {
  local c i old new changes
  for c in kube-scheduler kube-controller-manager; do
    old="" changes=0
    for i in $(seq 1 100); do
      if [ "$i" = 10 ]; then info "Waiting for $c to come back. This can take a few minutes after many restarts"; fi
      new=$(k -n kube-system get lease "$c" -o jsonpath='{.spec.renewTime}' 2>/dev/null || true)
      if [ -n "$new" ] && [ "$new" != "$old" ]; then old=$new changes=$((changes + 1)); fi
      if [ "$changes" -ge 3 ]; then break; fi
      sleep 2
    done
  done
}

# --- checks ---------------------------------------------------------------

PASS=0 TOTAL=0
not() { ! "$@"; }
eq() { [ "$1" = "$2" ]; }
has() { grep -aq -- "$2" <<<"$1"; }
jp() { k -n "$1" get "$2" -o jsonpath="$3" 2>/dev/null; }
# The newest running pod of an app, without pods that are on their way out.
running_pod() {
  k -n "$1" get pod -l "app=$2" --field-selector=status.phase=Running --sort-by=.metadata.creationTimestamp \
    -o go-template='{{range .items}}{{if not .metadata.deletionTimestamp}}pod/{{.metadata.name}}{{"\n"}}{{end}}{{end}}' 2>/dev/null | tail -1
}
connect() { k -n "$1" exec "$2" -- /agnhost connect --timeout=3s "$3"; }
cani() { local who=$1; shift; [ "$(k auth can-i "$@" --as="$who" 2>/dev/null)" = yes ]; }
answer() { sed -n "s/^$1=//p" "$WORK/answer.txt" 2>/dev/null | tr -d ' \r' | tail -1; }

check() {
  local text=$1
  shift
  TOTAL=$((TOTAL + 1))
  if "$@" >/dev/null 2>&1; then
    PASS=$((PASS + 1)); printf '  [ok]   %s\n' "$text"
  else
    printf '  [miss] %s\n' "$text"
  fi
}

# Install the sandbox runtime on both kind nodes. Nothing selects it until the
# task chooses the RuntimeClass. This follows the public gVisor containerd guide.
install_gvisor() {
  local version=20261012.0 arch dir node i
  mkdir -p "$ROOT/work/tools"
  arch=$(docker exec "$CP" uname -m)
  dir=$ROOT/work/tools/gvisor-$version
  if [ ! -x "$dir/runsc" ]; then
    mkdir -p "$dir"
    curl -fsSL --retry 3 -o "$dir/gvisor.tar.bz2" "https://storage.googleapis.com/gvisor/releases/release/$version/$arch/gvisor.tar.bz2"
    curl -fsSL --retry 3 -o "$dir/gvisor.tar.bz2.sha512" "https://storage.googleapis.com/gvisor/releases/release/$version/$arch/gvisor.tar.bz2.sha512"
    if command -v sha512sum >/dev/null 2>&1; then (cd "$dir" && sha512sum -c gvisor.tar.bz2.sha512); else (cd "$dir" && shasum -a 512 -c gvisor.tar.bz2.sha512); fi
    tar -xjf "$dir/gvisor.tar.bz2" -C "$dir"
    chmod +x "$dir/runsc" "$dir/containerd-shim-runsc-v1"
    rm "$dir/gvisor.tar.bz2"
  fi
  for node in "$CP" "$NODE"; do
    if on "$node" 'test ! -x /usr/local/bin/runsc'; then
      info "Installing gVisor on $node"
      docker cp "$dir/runsc" "$node:/usr/local/bin/runsc"
      docker cp "$dir/containerd-shim-runsc-v1" "$node:/usr/local/bin/containerd-shim-runsc-v1"
      docker cp "$dir/gvisor-bin" "$node:/usr/local/bin/gvisor-bin"
      on "$node" 'grep -q runtimes.runsc /etc/containerd/config.toml || cat >>/etc/containerd/config.toml <<INNER

[plugins."io.containerd.grpc.v1.cri".containerd.runtimes.runsc]
  runtime_type = "io.containerd.runsc.v1"
INNER
        systemctl restart containerd'
    fi
  done
  for i in $(seq 1 90); do api_ready && break; sleep 2; done
  k wait --for=condition=Ready node --all --timeout=180s > /dev/null
}
__END_OF_LAB_FILE__

cat >"$DIR/kind.yaml" <<'__END_OF_LAB_FILE__'
kind: Cluster
apiVersion: kind.x-k8s.io/v1alpha4
name: cks-labs
nodes:
  - role: control-plane
  - role: worker
__END_OF_LAB_FILE__

cat >"$DIR/labs/06-rbac.sh" <<'__END_OF_LAB_FILE__'
TITLE="The help desk that can become admin"
HD=system:serviceaccount:support:helpdesk

setup() {
  ns support
  k -n support create sa helpdesk >/dev/null
  k -n support create secret generic vault --from-literal=pin=0000 >/dev/null
  k apply -f - >/dev/null <<'YAML'
apiVersion: rbac.authorization.k8s.io/v1
kind: Role
metadata: {name: helpdesk, namespace: support}
rules:
  - {apiGroups: [""], resources: [pods, pods/log], verbs: [get, list]}
  - {apiGroups: [rbac.authorization.k8s.io], resources: [rolebindings], verbs: [get, list, create]}
  - {apiGroups: [rbac.authorization.k8s.io], resources: [roles], verbs: [get, list, bind]}
---
apiVersion: rbac.authorization.k8s.io/v1
kind: Role
metadata: {name: vault-reader, namespace: support}
rules:
  - {apiGroups: [""], resources: [secrets], verbs: [get, list]}
---
apiVersion: rbac.authorization.k8s.io/v1
kind: RoleBinding
metadata: {name: helpdesk, namespace: support}
roleRef: {apiGroup: rbac.authorization.k8s.io, kind: Role, name: helpdesk}
subjects: [{kind: ServiceAccount, name: helpdesk, namespace: support}]
---
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRole
metadata: {name: support-tools, labels: {lab: break-and-fix}}
aggregationRule:
  clusterRoleSelectors: [{matchLabels: {aggregate-to-support-tools: "true"}}]
rules: []
---
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRole
metadata: {name: support-tools-nodes, labels: {lab: break-and-fix, aggregate-to-support-tools: "true"}}
rules:
  - {apiGroups: [""], resources: [nodes], verbs: [get, list]}
---
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRole
metadata: {name: support-tools-login, labels: {lab: break-and-fix, aggregate-to-support-tools: "true"}}
rules:
  - {apiGroups: [""], resources: [users, groups], verbs: [impersonate]}
  - {apiGroups: [""], resources: [serviceaccounts/token], verbs: [create]}
---
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRoleBinding
metadata: {name: support-tools, labels: {lab: break-and-fix}}
roleRef: {apiGroup: rbac.authorization.k8s.io, kind: ClusterRole, name: support-tools}
subjects: [{kind: ServiceAccount, name: helpdesk, namespace: support}]
YAML
  sleep 5
}

verify() {
  check "helpdesk still lists pods in support" cani "$HD" list pods -n support
  check "helpdesk still reads pod logs in support" cani "$HD" get pods --subresource=log -n support
  check "helpdesk still lists nodes" cani "$HD" list nodes
  check "helpdesk cannot create role bindings" not cani "$HD" create rolebindings.rbac.authorization.k8s.io -n support
  check "helpdesk cannot bind roles" not cani "$HD" bind roles.rbac.authorization.k8s.io -n support
  check "helpdesk cannot impersonate users" not cani "$HD" impersonate users
  check "helpdesk cannot make tokens for other accounts" not cani "$HD" create serviceaccounts --subresource=token -n kube-system
  check "helpdesk cannot read Secrets" not cani "$HD" get secrets -n support
}
__END_OF_LAB_FILE__

cat >"$DIR/solutions/06-rbac.sh" <<'__END_OF_LAB_FILE__'
solve() {
  k apply -f - <<'YAML'
apiVersion: rbac.authorization.k8s.io/v1
kind: Role
metadata:
  name: helpdesk
  namespace: support
rules:
  - apiGroups: [""]
    resources: [pods, pods/log]
    verbs: [get, list]
YAML
  k delete clusterrole support-tools-login
  sleep 5
}
__END_OF_LAB_FILE__

cat >"$DIR/labs/12-hardened-and-broken.sh" <<'__END_OF_LAB_FILE__'
TITLE="Hardened until it broke"

setup() {
  ns forms
  k -n forms create secret generic intake --from-literal=token=not-a-real-token >/dev/null
  k apply -f - >/dev/null <<YAML
apiVersion: apps/v1
kind: Deployment
metadata: {name: intake, namespace: forms}
spec:
  selector: {matchLabels: {app: intake}}
  template:
    metadata: {labels: {app: intake}}
    spec:
      securityContext:
        runAsNonRoot: true
        seccompProfile: {type: RuntimeDefault}
      containers:
        - name: intake
          image: $BUSYBOX
          command: [sh, -c, "set -e; cat /etc/intake/token >/tmp/session; while true; do date >/data/last; sleep 2; done"]
          securityContext:
            allowPrivilegeEscalation: false
            readOnlyRootFilesystem: true
            capabilities: {drop: [ALL]}
          volumeMounts: [{name: token, mountPath: /etc/intake, readOnly: true}]
      volumes:
        - name: token
          secret: {secretName: intake, defaultMode: 0400}
YAML
}

verify() {
  local pod spec
  pod=$(running_pod forms intake)
  spec=$(k -n forms get deploy intake -o json | jq -c '.spec.template.spec')
  check "intake is rolled out" rollout forms intake 20s
  check "it does not run as root" eval '[ "$(k -n forms exec "$pod" -- id -u)" -gt 0 ]'
  check "it writes to /data" k -n forms exec "$pod" -- test -s /data/last
  check "the root filesystem is still read-only" eval 'echo "$spec" | jq -e ".containers[0].securityContext.readOnlyRootFilesystem"'
  check "the other restrictions are still there" \
    eval 'echo "$spec" | jq -e ".securityContext.runAsNonRoot and (.containers[0].securityContext | .allowPrivilegeEscalation == false and .capabilities.drop == [\"ALL\"] and (.capabilities.add // []) == [])"'
  check "the token is not readable for everyone" eval 'echo "$spec" | jq -e ".volumes[] | select(.secret) | .secret.defaultMode == 256"'
}
__END_OF_LAB_FILE__

cat >"$DIR/solutions/12-hardened-and-broken.sh" <<'__END_OF_LAB_FILE__'
solve() {
  k -n forms patch deploy intake -p '
spec:
  template:
    spec:
      securityContext:
        runAsUser: 1000
        fsGroup: 1000
      containers:
        - name: intake
          volumeMounts:
            - name: tmp
              mountPath: /tmp
            - name: data
              mountPath: /data
      volumes:
        - name: tmp
          emptyDir: {}
        - name: data
          emptyDir: {}'
  rollout forms intake
  sleep 3
}
__END_OF_LAB_FILE__

echo "Done. Now run:"
echo "  cd $DIR"
echo "  bash lab.sh up"
