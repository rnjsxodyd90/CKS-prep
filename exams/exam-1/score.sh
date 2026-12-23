#!/usr/bin/env bash
# Score exam 1. Exit code 0 means 67% or more.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
. "$HERE/../../scripts/lib.sh"
WORK=$ROOT/work/exam-1
need docker kubectl jq
[ -d "$WORK" ] || die "Run setup.sh first"

connect() { k -n "$1" exec "$2" -- /agnhost connect --timeout=3s "$3"; }
cani() { [ "$(k auth can-i "$@" --as=system:serviceaccount:ci:deployer 2>/dev/null)" = yes ]; }
running_pod() { k -n "$1" get pod -l "app=$2" --field-selector=status.phase=Running --sort-by=.metadata.creationTimestamp -o name 2>/dev/null | tail -1; }
rolled_out() { k -n "$1" rollout status "deploy/$2" --timeout=20s; }
default_deny() {
  k -n orders get netpol default-deny -o json |
    jq -e '.spec | .podSelector == {} and (.policyTypes | sort) == ["Egress", "Ingress"] and (.ingress // []) == [] and (.egress // []) == []'
}
# scratch and earlier stages need no tag. All other images need one, and not latest.
fixed_tags() {
  awk '/^FROM / {
    if ($2 != "scratch" && !($2 in stage) && ($2 !~ /[:@]/ || $2 ~ /:latest$/)) bad = 1
    if (tolower($3) == "as") stage[$4] = 1
  } END { exit bad }' "$WORK/Dockerfile"
}

task "Network policies"
check "a policy named default-deny covers ingress and egress of every pod" default_deny
check "web in storefront reaches api" connect storefront web api.orders.svc.cluster.local:8080
check "batch in storefront cannot reach api" not connect storefront batch api.orders.svc.cluster.local:8080
check "api reaches db" connect orders api db.orders.svc.cluster.local:8080
check "web cannot reach db" not connect storefront web db.orders.svc.cluster.local:8080
check "api cannot reach web in storefront" not connect orders api web.storefront.svc.cluster.local:8080

task "Ingress with TLS"
check "Secret portal-tls has the right type" eq "$(jp portal secret/portal-tls '{.type}')" kubernetes.io/tls
check "the Secret holds the given certificate" \
  eq "$(jp portal secret/portal-tls '{.data.tls\.crt}' | base64 -d 2>/dev/null)" "$(cat "$WORK/tls.crt")"
check "the Ingress uses the Secret for the host" \
  eq "$(jp portal ingress/portal '{.spec.tls[0].secretName}/{.spec.tls[0].hosts[0]}')" portal-tls/portal.cks.local
check "the rule sends the host to Service portal, port 80" \
  eq "$(jp portal ingress/portal '{.spec.rules[0].host}/{.spec.rules[0].http.paths[0].backend.service.name}/{.spec.rules[0].http.paths[0].backend.service.port.number}')" portal.cks.local/portal/80
check "the class is nginx" eq "$(jp portal ingress/portal '{.spec.ingressClassName}')" nginx

task "Least-privilege RBAC"
check "the cluster-admin binding is gone" not k get clusterrolebinding deployer-admin
check "deployer can create, patch and list Deployments in ci" \
  eval 'cani create deployments.apps -n ci && cani patch deployments.apps -n ci && cani list deployments.apps -n ci'
check "deployer cannot delete Deployments in ci" not cani delete deployments.apps -n ci
check "deployer cannot read Secrets in ci" not cani get secrets -n ci
check "deployer has no access to other namespaces" not cani list deployments.apps -n kube-system

task "ServiceAccount tokens"
pod=$(running_pod reports exporter)
check "ServiceAccount exporter does not mount tokens by default" eq "$(jp reports sa/exporter '{.automountServiceAccountToken}')" false
check "the Deployment uses ServiceAccount exporter" eq "$(jp reports deploy/exporter '{.spec.template.spec.serviceAccountName}')" exporter
check "the projected token has the right audience and lifetime" \
  has "$(k -n reports get deploy exporter -o json | jq -c '[.spec.template.spec.volumes[]?.projected.sources[]?.serviceAccountToken | select(.)] | map([.audience, .expirationSeconds])')" '\["reports-api",3600\]'
check "the token is in the running pod" k -n reports exec "$pod" -- test -s /var/run/secrets/tokens/api-token
check "the default token is not in the running pod" \
  eq "$(k -n reports exec "$pod" -- sh -c 'test -e /var/run/secrets/kubernetes.io/serviceaccount || echo absent' 2>/dev/null)" absent

task "seccomp"
check "the profile is on the worker node" on "$NODE" "test -s /var/lib/kubelet/seccomp/profiles/no-mkdir.json"
check "the pod uses the Localhost profile" \
  has "$(jp builds pod/builder '{..seccompProfile}')" '"localhostProfile":"profiles/no-mkdir.json"'
check "the pod runs" eq "$(jp builds pod/builder '{.status.phase}')" Running
check "mkdir fails, but writing a file works" \
  eq "$(k -n builds exec builder -- sh -c 'touch /tmp/a && ! mkdir /tmp/b 2>/dev/null && echo yes' 2>/dev/null)" yes

task "Pod Security Standards"
check "the namespace enforces restricted" \
  eq "$(jp checkout ns/checkout '{.metadata.labels.pod-security\.kubernetes\.io/enforce}')" restricted
check "a privileged pod is rejected" not k -n checkout run probe --image="$AGNHOST" --privileged --dry-run=server
check "cart is rolled out" rolled_out checkout cart
check "the running cart pod is not privileged" \
  eq "$(jp checkout "$(running_pod checkout cart)" '{.spec.containers[0].securityContext.allowPrivilegeEscalation}')" false

task "Dockerfile"
df=$(grep -vE '^[[:space:]]*(#|$)' "$WORK/Dockerfile")
check "every external image has a fixed tag or digest" fixed_tags
check "the build has at least two stages" eval '[ "$(printf "%s\n" "$df" | grep -c "^FROM ")" -ge 2 ]'
check "no password in the file" not has "$df" 'PASSWORD'
check "no extra packages" not has "$df" 'apt-get install'
last_user=$(printf '%s\n' "$df" | awk '/^FROM /{u=""} /^USER /{u=$2} END{print u}')
check "the final stage runs as a numeric non-root user" eval '[[ "$last_user" =~ ^[1-9][0-9]*(:[0-9]+)?$ ]]'
check "the entrypoint is unchanged" has "$df" 'ENTRYPOINT \["/app"\]'

task "Permitted registries"
check "an image from registry.k8s.io is accepted" k -n platform run ok --image="$AGNHOST" --dry-run=server
check "an image from another registry is rejected" not k -n platform run bad --image=docker.io/library/nginx:1.29 --dry-run=server
init_pod='{"apiVersion":"v1","kind":"Pod","metadata":{"name":"bad-init"},"spec":{"initContainers":[{"name":"i","image":"quay.io/x/y:1"}],"containers":[{"name":"c","image":"registry.k8s.io/pause:3.10"}]}}'
check "init containers are checked too" eval 'k -n platform auth can-i create pods >/dev/null && ! printf "%s" "$init_pod" | k -n platform apply --dry-run=server -f -'
check "unlabelled namespaces are not affected" k -n default run other --image=docker.io/library/nginx:1.29 --dry-run=server
check "the policy is a ValidatingAdmissionPolicy" k get validatingadmissionpolicy approved-registries

task "Audit logging"
since=$(date -u +%Y-%m-%dT%H:%M:%S)
k -n billing create secret generic audit-probe --from-literal=a=b >/dev/null 2>&1
k -n billing run audit-probe --image="$AGNHOST" --restart=Never -- pause >/dev/null 2>&1
k -n billing get deployments >/dev/null 2>&1
k -n billing delete secret/audit-probe pod/audit-probe --wait=false >/dev/null 2>&1
sleep 3
events=$(on "$CP" "cat /var/log/kubernetes/audit/audit.log" 2>/dev/null | jq -c --arg t "$since" 'select(.requestReceivedTimestamp >= $t)' 2>/dev/null)
levels() { printf '%s' "$events" | jq -r "select($1) | .level" | sort -u; }
check "Secret events are logged at Metadata" eq "$(levels '.objectRef.resource=="secrets"')" Metadata
check "pod creation in billing is logged at RequestResponse" \
  eq "$(levels '.objectRef.resource=="pods" and .objectRef.namespace=="billing" and .verb=="create"')" RequestResponse
check "nothing else is logged" \
  eval '[ -n "$events" ] && [ -z "$(levels ".objectRef.resource!=\"secrets\" and .objectRef.resource!=\"configmaps\" and .objectRef.resource!=\"pods\"")" ]'
check "the RequestReceived stage is left out" eval '[ -n "$events" ] && ! has "$events" "\"stage\":\"RequestReceived\""'
args=$(apiserver_args)
check "rotation: 7 days, 2 backups, 50 MB" \
  eval 'has "$args" "--audit-log-maxage=7" && has "$args" "--audit-log-maxbackup=2" && has "$args" "--audit-log-maxsize=50"'

task "Immutable container"
pod=$(running_pod media thumbnailer)
check "the root filesystem is read-only" \
  eq "$(jp media "$pod" '{.spec.containers[0].securityContext.readOnlyRootFilesystem}')" true
check "thumbnailer is rolled out" rolled_out media thumbnailer
check "the app still writes to /cache" k -n media exec "$pod" -- test -s /cache/last-run
check "/cache is an emptyDir" has "$(jp media "$pod" '{.spec.volumes[*].emptyDir}')" '{'
check "writing anywhere else fails" \
  eq "$(k -n media exec "$pod" -- sh -c 'touch /etc/x 2>/dev/null || echo denied' 2>/dev/null)" denied

finish
