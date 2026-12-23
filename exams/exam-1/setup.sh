#!/usr/bin/env bash
# Put the cluster and work/exam-1 into the unsolved state of exam 1.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
. "$HERE/../../scripts/lib.sh"
WORK=$ROOT/work/exam-1
need docker kubectl openssl

reset_apiserver
on "$CP" "rm -rf /etc/kubernetes/audit /var/log/kubernetes/audit"
on "$NODE" "rm -rf /var/lib/kubelet/seccomp/profiles"

info "Creating the exam namespaces"
fresh_namespaces orders storefront portal ci reports builds checkout platform billing media
k delete clusterrolebinding deployer-admin --ignore-not-found >/dev/null
k delete validatingadmissionpolicybinding,validatingadmissionpolicy approved-registries --ignore-not-found >/dev/null
k apply -f "$HERE/setup.yaml" >/dev/null

rm -rf "$WORK" && mkdir -p "$WORK"
openssl req -x509 -newkey rsa:2048 -nodes -days 30 -subj "/CN=portal.cks.local" \
  -keyout "$WORK/tls.key" -out "$WORK/tls.crt" 2>/dev/null

cat >"$WORK/no-mkdir.json" <<'JSON'
{
  "defaultAction": "SCMP_ACT_ALLOW",
  "syscalls": [
    {"names": ["mkdir", "mkdirat"], "action": "SCMP_ACT_ERRNO"}
  ]
}
JSON

cat >"$WORK/builder.yaml" <<'YAML'
apiVersion: v1
kind: Pod
metadata:
  name: builder
  namespace: builds
spec:
  nodeSelector:
    kubernetes.io/hostname: cks-prep-worker
  containers:
    - name: builder
      image: registry.k8s.io/e2e-test-images/agnhost:2.53
      args: [pause]
YAML

cat >"$WORK/Dockerfile" <<'DOCKER'
FROM golang:latest
ENV DB_PASSWORD=changeme-123
WORKDIR /src
COPY . .
RUN apt-get update && apt-get install -y curl vim
RUN CGO_ENABLED=0 go build -o /app ./cmd/app
USER root
ENTRYPOINT ["/app"]
DOCKER

k wait -n orders --for=condition=Ready pod --all --timeout=180s >/dev/null
k wait -n storefront --for=condition=Ready pod --all --timeout=180s >/dev/null
for d in reports/exporter checkout/cart media/thumbnailer; do
  k -n "${d%/*}" rollout status "deploy/${d#*/}" --timeout=120s >/dev/null
done
info "Exam 1 is ready. Questions: exams/exam-1/questions.md"
