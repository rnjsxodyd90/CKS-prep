#!/usr/bin/env bash
# Apply the reference solutions of exam 1. CI uses this to test the scoring.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
. "$HERE/../../scripts/lib.sh"
WORK=$ROOT/work/exam-1
S=$HERE/solutions

k apply -f "$S/01-network-policies.yaml"

k -n portal create secret tls portal-tls --cert="$WORK/tls.crt" --key="$WORK/tls.key"
k apply -f "$S/02-ingress.yaml"

k delete clusterrolebinding deployer-admin
k -n ci create role deployer --verb=get,list,create,update,patch --resource=deployments.apps
k -n ci create rolebinding deployer --role=deployer --serviceaccount=ci:deployer

k apply -f "$S/04-exporter.yaml"

on "$NODE" "mkdir -p /var/lib/kubelet/seccomp/profiles"
docker cp "$WORK/no-mkdir.json" "$NODE:/var/lib/kubelet/seccomp/profiles/no-mkdir.json"
k apply -f "$S/05-builder.yaml"

k label namespace checkout pod-security.kubernetes.io/enforce=restricted --overwrite
k apply -f "$S/06-cart.yaml"

cp "$S/07-Dockerfile" "$WORK/Dockerfile"

k apply -f "$S/08-approved-registries.yaml"

on "$CP" "mkdir -p /etc/kubernetes/audit /var/log/kubernetes/audit"
docker cp "$S/09-audit-policy.yaml" "$CP:/etc/kubernetes/audit/policy.yaml"
patch_apiserver '[
  {"op":"add","path":"/spec/containers/0/command/-","value":"--audit-policy-file=/etc/kubernetes/audit/policy.yaml"},
  {"op":"add","path":"/spec/containers/0/command/-","value":"--audit-log-path=/var/log/kubernetes/audit/audit.log"},
  {"op":"add","path":"/spec/containers/0/command/-","value":"--audit-log-maxage=7"},
  {"op":"add","path":"/spec/containers/0/command/-","value":"--audit-log-maxbackup=2"},
  {"op":"add","path":"/spec/containers/0/command/-","value":"--audit-log-maxsize=50"},
  {"op":"add","path":"/spec/containers/0/volumeMounts/-","value":{"name":"audit-policy","mountPath":"/etc/kubernetes/audit","readOnly":true}},
  {"op":"add","path":"/spec/containers/0/volumeMounts/-","value":{"name":"audit-log","mountPath":"/var/log/kubernetes/audit"}},
  {"op":"add","path":"/spec/volumes/-","value":{"name":"audit-policy","hostPath":{"path":"/etc/kubernetes/audit","type":"DirectoryOrCreate"}}},
  {"op":"add","path":"/spec/volumes/-","value":{"name":"audit-log","hostPath":{"path":"/var/log/kubernetes/audit","type":"DirectoryOrCreate"}}}
]'
wait_apiserver with --audit-policy-file

k -n media patch deploy thumbnailer --patch-file "$S/10-thumbnailer.patch.yaml"

for d in reports/exporter checkout/cart media/thumbnailer; do
  k -n "${d%/*}" rollout status "deploy/${d#*/}" --timeout=120s
done
k -n builds wait --for=condition=Ready pod/builder --timeout=60s
# Old pods must be gone before the score looks at the running ones.
sleep 35
