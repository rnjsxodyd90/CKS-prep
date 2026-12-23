#!/usr/bin/env bash
# Apply the reference solutions of exam 2. CI uses this to test the scoring.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
. "$HERE/../../scripts/lib.sh"
WORK=$ROOT/work/exam-2
S=$HERE/solutions
need bom jq openssl

on "$NODE" "sed -i -e '/^  anonymous:/{n;s/true/false/}' -e 's/^  mode: AlwaysAllow/  mode: Webhook/' -e 's/^readOnlyPort: .*/readOnlyPort: 0/' $KUBELET && systemctl restart kubelet"

k delete clusterrolebinding public-view
on "$CP" "mkdir -p /etc/kubernetes/auth"
docker cp "$S/02-authentication.yaml" "$CP:/etc/kubernetes/auth/config.yaml"
patch_apiserver '[
  {"op":"add","path":"/spec/containers/0/command/-","value":"--authentication-config=/etc/kubernetes/auth/config.yaml"},
  {"op":"add","path":"/spec/containers/0/volumeMounts/-","value":{"name":"auth-config","mountPath":"/etc/kubernetes/auth","readOnly":true}},
  {"op":"add","path":"/spec/volumes/-","value":{"name":"auth-config","hostPath":{"path":"/etc/kubernetes/auth","type":"DirectoryOrCreate"}}}
]'
wait_apiserver with --authentication-config

on "$NODE" "systemctl disable --now metrics-relay && rm /etc/systemd/system/metrics-relay.service /usr/local/bin/metrics-relay && systemctl daemon-reload"

key=$(openssl rand -base64 32)
sed "s|REPLACE_WITH_32_RANDOM_BYTES_IN_BASE64|$key|" "$S/04-encryption.template.yaml" |
  docker exec -i "$CP" bash -c 'umask 077; mkdir -p /etc/kubernetes/enc; cat >/etc/kubernetes/enc/config.yaml'
patch_apiserver '[
  {"op":"add","path":"/spec/containers/0/command/-","value":"--encryption-provider-config=/etc/kubernetes/enc/config.yaml"},
  {"op":"add","path":"/spec/containers/0/volumeMounts/-","value":{"name":"enc-config","mountPath":"/etc/kubernetes/enc","readOnly":true}},
  {"op":"add","path":"/spec/volumes/-","value":{"name":"enc-config","hostPath":{"path":"/etc/kubernetes/enc","type":"DirectoryOrCreate"}}}
]'
wait_apiserver with --encryption-provider-config
k get secrets --all-namespaces -o json | k replace -f -

k apply -f "$S/05-sender.yaml"

k apply -f "$S/06-runtimeclass.yaml"
k -n untrusted patch deploy runner -p '{"spec":{"template":{"spec":{"runtimeClassName":"sandboxed"}}}}'

for d in alpha beta gamma; do
  image=$(jp catalog "deploy/$d" '{.spec.template.spec.containers[0].image}')
  bom generate --image "$image" --format json --output "$WORK/$d.json"
  if jq -e '[.packages[].name] | index("apk-tools") != null' "$WORK/$d.json" >/dev/null; then
    cp "$WORK/$d.json" "$WORK/sbom.json"
    k -n catalog scale deploy "$d" --replicas=0
  fi
done

digest=$(on "$NODE" "crictl inspecti -o json $AGNHOST" | jq -r '.status.repoDigests[0]' | sed 's/.*@//')
k -n release set image deploy/gateway "gateway=$AGNHOST@$digest"

jq -r 'select(.objectRef.namespace == "treasury" and .objectRef.resource == "secrets" and .verb == "list" and .responseStatus.code == 200)
  | "user=\(.user.username)\nip=\(.sourceIPs[0])"' "$WORK/audit.log" >"$WORK/finding.txt"
k -n treasury delete rolebinding nightly-job

for d in ingest resize notify; do
  processes=$(k -n batch-jobs exec "deploy/$d" -- ps -o pid,args)
  if printf '%s' "$processes" | grep -q /tmp/; then
    printf '%s\n' "$processes" >"$WORK/evidence.txt"
    k -n batch-jobs scale deploy "$d" --replicas=0
  fi
done

for d in mailer/sender untrusted/runner release/gateway; do
  k -n "${d%/*}" rollout status "deploy/${d#*/}" --timeout=120s
done
sleep 35
