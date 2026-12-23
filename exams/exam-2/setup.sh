#!/usr/bin/env bash
# Put the cluster and work/exam-2 into the unsolved state of exam 2.
# Spoilers inside: do not read this file before you try the exam.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
. "$HERE/../../scripts/lib.sh"
WORK=$ROOT/work/exam-2
need docker kubectl

reset_apiserver
on "$CP" "rm -rf /etc/kubernetes/auth /etc/kubernetes/enc"

info "Creating the exam namespaces"
fresh_namespaces vault mailer untrusted catalog release treasury ops batch-jobs
k delete runtimeclass sandboxed --ignore-not-found >/dev/null
k delete clusterrolebinding public-view --ignore-not-found >/dev/null
k apply -f "$HERE/setup.yaml" >/dev/null
rm -rf "$WORK" && mkdir -p "$WORK"

info "Preparing node $NODE"
on "$NODE" "cp /root/kubelet.orig.yaml $KUBELET &&
  sed -i -e '/^  anonymous:/{n;s/false/true/}' -e 's/^  mode: Webhook/  mode: AlwaysAllow/' $KUBELET &&
  echo 'readOnlyPort: 10255' >>$KUBELET &&
  systemctl restart kubelet"
docker exec -i "$NODE" bash -c 'cat >/usr/local/bin/metrics-relay && chmod +x /usr/local/bin/metrics-relay' <<'PERL'
#!/usr/bin/perl
use IO::Socket::INET;
my $s = IO::Socket::INET->new(LocalPort => 7777, Listen => 5, ReuseAddr => 1) or die $!;
while (my $c = $s->accept) { print $c "relay\n"; close $c; }
PERL
docker exec -i "$NODE" bash -c 'cat >/etc/systemd/system/metrics-relay.service' <<'UNIT'
[Unit]
Description=Metrics relay
[Service]
ExecStart=/usr/local/bin/metrics-relay
Restart=always
[Install]
WantedBy=multi-user.target
UNIT
on "$NODE" "systemctl daemon-reload && systemctl enable --now metrics-relay" >/dev/null 2>&1

# event <minute> <user> <ip> <verb> <resource> <namespace> <code>
event() {
  printf '{"kind":"Event","apiVersion":"audit.k8s.io/v1","level":"Metadata","stage":"ResponseComplete","verb":"%s","user":{"username":"%s"},"sourceIPs":["%s"],"objectRef":{"resource":"%s","namespace":"%s","apiVersion":"v1"},"responseStatus":{"code":%s},"requestReceivedTimestamp":"2026-11-14T02:%02d:07.000000Z"}\n' \
    "$4" "$2" "$3" "$5" "$6" "$7" "$1"
}
for m in $(seq 0 59); do
  event "$m" system:node:cks-prep-worker 172.18.0.3 get configmaps kube-system 200
  event "$m" system:serviceaccount:treasury:ledger 10.244.1.12 get secrets treasury 200
  event "$m" system:serviceaccount:ops:backup-agent 10.244.1.30 list pods ops 200
  [ $((m % 9)) -eq 4 ] && event "$m" system:serviceaccount:ops:grafana 10.244.1.41 list secrets treasury 403
  [ "$m" -eq 37 ] && event "$m" system:serviceaccount:ops:backup-agent 203.0.113.77 list secrets treasury 200
  [ "$m" -eq 48 ] && event "$m" system:serviceaccount:ops:backup-agent 10.244.1.30 list secrets ops 200
done >"$WORK/audit.log" || true

for d in mailer/sender untrusted/runner catalog/alpha catalog/beta catalog/gamma release/gateway batch-jobs/ingest batch-jobs/resize batch-jobs/notify; do
  k -n "${d%/*}" rollout status "deploy/${d#*/}" --timeout=180s >/dev/null
done
k -n batch-jobs exec deploy/resize -- sh -c \
  'printf "#!/bin/sh\nwhile true; do sleep 5; done\n" >/tmp/.kworker; chmod +x /tmp/.kworker; nohup /tmp/.kworker >/dev/null 2>&1 </dev/null &'
k wait --for=condition=Ready "node/$NODE" --timeout=90s >/dev/null
info "Exam 2 is ready. Questions: exams/exam-2/questions.md"
