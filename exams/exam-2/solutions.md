# Solutions of practice exam 2

The files in [solutions/](solutions) are the ones that CI applies and scores. `k` is `kubectl`.

## Task 1: kubelet

In `/var/lib/kubelet/config.yaml` on `cks-prep-worker`:

```yaml
authentication:
  anonymous:
    enabled: false
  webhook:
    enabled: true
authorization:
  mode: Webhook
readOnlyPort: 0
```

```bash
systemctl restart kubelet
curl -sk https://127.0.0.1:10250/pods    # Unauthorized
```

## Task 2: Anonymous access to the API server

Unauthenticated requests are in the group `system:unauthenticated`:

```bash
k get clusterrolebinding -o wide | grep unauthenticated
k delete clusterrolebinding public-view
```

Leave `system:public-info-viewer` alone: kubeadm clusters have it by default, and the configuration below closes `/version` anyway.

Save [02-authentication.yaml](solutions/02-authentication.yaml) as `/etc/kubernetes/auth/config.yaml` on the control plane node. In `kube-apiserver.yaml`, add `--authentication-config=/etc/kubernetes/auth/config.yaml` and mount `/etc/kubernetes/auth`, in the same way as for [audit logging](../exam-1/solutions.md#task-9-audit-logging).

`--anonymous-auth=false` looks simpler. But the probes of the API server pod are anonymous too, so the kubelet would restart it again and again.

## Task 3: Unneeded service on the node

On `cks-prep-worker`:

```bash
ss -tlnp | grep 7777              # shows the PID
systemctl status PID              # shows metrics-relay.service
systemctl cat metrics-relay       # shows the unit file and the program
systemctl disable --now metrics-relay
rm /etc/systemd/system/metrics-relay.service /usr/local/bin/metrics-relay
systemctl daemon-reload
```

If you only kill the process, systemd starts it again.

## Task 4: Encryption at rest

[04-encryption.template.yaml](solutions/04-encryption.template.yaml)

```bash
head -c 32 /dev/urandom | base64         # the key
chmod 600 /etc/kubernetes/enc/config.yaml
```

Add `--encryption-provider-config=/etc/kubernetes/enc/config.yaml` to the API server and mount `/etc/kubernetes/enc`. After the restart, write all Secrets again, because only new writes are encrypted:

```bash
k get secrets -A -o json | k replace -f -
k -n kube-system exec etcd-cks-prep-control-plane -- etcdctl \
  --cacert=/etc/kubernetes/pki/etcd/ca.crt --cert=/etc/kubernetes/pki/etcd/server.crt \
  --key=/etc/kubernetes/pki/etcd/server.key get /registry/secrets/vault/root-token
```

The value now starts with `k8s:enc:secretbox:v1:key1`. The order of the providers matters: the first one writes, all of them read. With `identity` first, nothing is encrypted.

## Task 5: Secrets as files

[05-sender.yaml](solutions/05-sender.yaml)

Environment variables end up in crash reports and child processes. A mounted Secret does not, and it is updated when the Secret changes.

## Task 6: RuntimeClass

[06-runtimeclass.yaml](solutions/06-runtimeclass.yaml)

```bash
k apply -f exams/exam-2/solutions/06-runtimeclass.yaml
k -n untrusted patch deploy runner -p '{"spec":{"template":{"spec":{"runtimeClassName":"sandboxed"}}}}'
```

`handler` is a top-level field, not part of a `spec`. It must be the name of a runtime in the containerd configuration.

## Task 7: SBOM

```bash
k -n catalog get deploy -o wide          # shows the images
bom generate --image IMAGE --format json --output work/exam-2/sbom.json
# or: trivy image --format spdx-json --output work/exam-2/sbom.json IMAGE
jq -r '.packages[].name' work/exam-2/sbom.json | grep apk-tools
k -n catalog scale deploy beta --replicas=0
```

It is `beta`: the agnhost image is based on Alpine.

## Task 8: Image digest

```bash
docker exec cks-prep-worker crictl inspecti -o json registry.k8s.io/e2e-test-images/agnhost:2.53 | jq -r '.status.repoDigests[0]'
k -n release set image deploy/gateway gateway=registry.k8s.io/e2e-test-images/agnhost:2.53@sha256:...
```

With both a tag and a digest, only the digest counts. The tag is there for people.

## Task 9: Audit log investigation

```bash
jq -r 'select(.objectRef.resource == "secrets" and .objectRef.namespace == "treasury" and .verb == "list")
  | [.requestReceivedTimestamp, .user.username, .sourceIPs[0], .responseStatus.code] | @tsv' work/exam-2/audit.log
```

`grafana` tried it too, but got code 403. The only success is `system:serviceaccount:ops:backup-agent` from `203.0.113.77`.

```bash
k -n treasury get rolebinding -o wide
k -n treasury delete rolebinding nightly-job
```

In a real incident, also delete the pods that use the ServiceAccount, and replace every Secret in the namespace: the attacker has already read them.

## Task 10: Compromised workload

```bash
for d in ingest resize notify; do echo "== $d"; k -n batch-jobs exec deploy/$d -- ps -o pid,args; done
k -n batch-jobs exec deploy/resize -- ps -o pid,args >work/exam-2/evidence.txt
k -n batch-jobs scale deploy resize --replicas=0
```

`/tmp/.kworker` in `resize` is not in the image. The name copies a kernel thread, which is a common trick. If there is no `ps` in the image, use `crictl` and `ps` on the node.
