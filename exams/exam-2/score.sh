#!/usr/bin/env bash
# Score exam 2. Exit code 0 means 67% or more.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
. "$HERE/../../scripts/lib.sh"
WORK=$ROOT/work/exam-2
need docker kubectl jq
[ -d "$WORK" ] || die "Run setup.sh first"

http() { on "$1" "curl -sk -o /dev/null -w '%{http_code}' --max-time 5 $2" 2>/dev/null; }
rolled_out() { k -n "$1" rollout status "deploy/$2" --timeout=20s; }
replicas() { jp "$1" "deploy/$2" '{.spec.replicas}'; }
in_etcd() {
  k -n kube-system exec "etcd-$CP" -- etcdctl --endpoints=https://127.0.0.1:2379 \
    --cacert=/etc/kubernetes/pki/etcd/ca.crt --cert=/etc/kubernetes/pki/etcd/server.crt \
    --key=/etc/kubernetes/pki/etcd/server.key get "/registry/secrets/$1" --print-value-only 2>/dev/null | head -c 20 | tr -d '\0'
}

task "kubelet"
check "anonymous requests get 401" eq "$(http "$NODE" https://127.0.0.1:10250/pods)" 401
check "the read-only port is closed" eq "$(http "$NODE" http://127.0.0.1:10255/pods)" 000
check "authorization mode is Webhook" on "$NODE" "grep -qE '^  mode: Webhook' $KUBELET"
check "the node is Ready" k wait --for=condition=Ready "node/$NODE" --timeout=30s

task "Anonymous access to the API server"
check "the binding public-view is gone" not k get clusterrolebinding public-view
check "anonymous requests to /livez work" eq "$(http "$CP" https://127.0.0.1:6443/livez)" 200
check "anonymous requests to /version get 401" eq "$(http "$CP" https://127.0.0.1:6443/version)" 401
check "anonymous requests to the API get 401" eq "$(http "$CP" https://127.0.0.1:6443/api/v1/namespaces)" 401
check "the API server is ready" k get --raw /readyz

task "Unneeded service on the node"
check "port 7777 is closed" not on "$NODE" "exec 3<>/dev/tcp/127.0.0.1/7777"
check "the service is not active" not on "$NODE" "systemctl is-active --quiet metrics-relay"
check "the unit file is gone" not on "$NODE" "test -e /etc/systemd/system/metrics-relay.service"
check "the program is gone" not on "$NODE" "test -e /usr/local/bin/metrics-relay"

task "Encryption at rest"
check "the API server uses the configuration file" has "$(apiserver_args)" '--encryption-provider-config=/etc/kubernetes/enc/config.yaml'
check "the existing Secret is encrypted in etcd" has "$(in_etcd vault/root-token)" '^k8s:enc:'
k -n vault create secret generic score-probe --from-literal=a=b >/dev/null 2>&1
check "new Secrets are encrypted in etcd" has "$(in_etcd vault/score-probe)" '^k8s:enc:'
k -n vault delete secret score-probe >/dev/null 2>&1
check "the API still returns the Secret" eq "$(jp vault secret/root-token '{.data.token}' | base64 -d 2>/dev/null)" not-a-real-token
check "only root can read the configuration file" eq "$(on "$CP" "stat -c %a /etc/kubernetes/enc/config.yaml" 2>/dev/null)" 600

task "Secrets as files"
check "the password is not in the environment" not k -n mailer exec deploy/sender -- printenv SMTP_PASSWORD
check "the Deployment has no Secret in env" not has "$(jp mailer deploy/sender '{.spec.template.spec.containers[0]}')" secretKeyRef
check "the password is at /etc/smtp/password" eq "$(k -n mailer exec deploy/sender -- cat /etc/smtp/password 2>/dev/null)" not-a-real-password
check "the mount is read-only" \
  has "$(k -n mailer get deploy sender -o json | jq -c '.spec.template.spec.containers[0].volumeMounts[]? | select(.mountPath=="/etc/smtp") | .readOnly')" true

task "RuntimeClass"
check "RuntimeClass sandboxed has the right handler" eq "$(k get runtimeclass sandboxed -o jsonpath='{.handler}' 2>/dev/null)" test-handler
check "runner uses it" eq "$(jp untrusted deploy/runner '{.spec.template.spec.runtimeClassName}')" sandboxed
check "runner is rolled out" rolled_out untrusted runner

task "SBOM"
check "sbom.json is SPDX JSON" jq -e '.spdxVersion | startswith("SPDX-")' "$WORK/sbom.json"
check "it lists the package apk-tools" jq -e '[.packages[].name] | index("apk-tools") != null' "$WORK/sbom.json"
check "the right Deployment is scaled to 0" eq "$(replicas catalog beta)" 0
check "the other two still run" eval '[ "$(replicas catalog alpha)" = 1 ] && [ "$(replicas catalog gamma)" = 1 ]'

task "Image digest"
image=$(jp release deploy/gateway '{.spec.template.spec.containers[0].image}')
check "the image has a digest" has "$image" '^registry.k8s.io/e2e-test-images/agnhost\(:2.53\)\{0,1\}@sha256:[0-9a-f]\{64\}$'
check "it is the digest of agnhost:2.53" \
  eq "${image#*@}" "$(on "$NODE" "crictl inspecti -o json $AGNHOST" 2>/dev/null | jq -r '.status.repoDigests[0]' | sed 's/.*@//')"
check "gateway is rolled out" rolled_out release gateway

task "Audit log investigation"
check "the right user" grep -qx 'user=system:serviceaccount:ops:backup-agent' "$WORK/finding.txt"
check "the right source address" grep -qx 'ip=203.0.113.77' "$WORK/finding.txt"
check "the user has lost access" eq "$(k auth can-i list secrets -n treasury --as=system:serviceaccount:ops:backup-agent 2>/dev/null)" no
check "ledger still has access" eq "$(k auth can-i get secrets -n treasury --as=system:serviceaccount:treasury:ledger 2>/dev/null)" yes

task "Compromised workload"
check "evidence.txt shows the process" grep -q '/tmp/.kworker' "$WORK/evidence.txt"
check "the Deployment is scaled to 0" eq "$(replicas batch-jobs resize)" 0
check "the other two still run" eval '[ "$(replicas batch-jobs ingest)" = 1 ] && [ "$(replicas batch-jobs notify)" = 1 ]'

finish
