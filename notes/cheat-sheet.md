# Cheat sheet

Commands and YAML per domain. Topics marked *not in the exams* have no task in this repository, so CI does not test those snippets.

## Cluster Setup (15%)

**Network policies.** A pod with no policy accepts everything. In `from` and `to`, two selectors in one list item mean AND, two list items mean OR. With default-deny egress, allow DNS (port 53, UDP and TCP). Example: [exam 1, task 1](../exams/exam-1/solutions/01-network-policies.yaml).

Block the metadata service of a cloud provider (*not in the exams*):

```yaml
egress:
  - to:
      - ipBlock:
          cidr: 0.0.0.0/0
          except: [169.254.169.254/32]
```

**CIS benchmark** (*not in the exams*):

```bash
kube-bench run --targets=master
kube-bench run --targets=node --check=4.2.1
```

**Verify a binary** (*not in the exams*):

```bash
curl -LO "https://dl.k8s.io/v1.37.0/bin/linux/amd64/kubelet.sha256"
echo "$(cat kubelet.sha256)  /usr/bin/kubelet" | sha256sum --check
```

## Cluster Hardening (15%)

**RBAC.** Find who has too much access:

```bash
k get clusterrolebinding -o wide | grep cluster-admin
k auth can-i --list -n ci --as=system:serviceaccount:ci:deployer
```

**API server flags to know:**

| Flag | Safe value |
|---|---|
| `--authorization-mode` | `Node,RBAC` |
| `--enable-admission-plugins` | includes `NodeRestriction` |
| `--profiling` | `false` |
| `--anonymous-auth=false` | also breaks the probes of a kubeadm API server, so prefer an [AuthenticationConfiguration](../exams/exam-2/solutions/02-authentication.yaml) |

**Upgrade a worker node** (*not in the exams*). The control plane goes first, one minor version at a time:

```bash
k drain NODE --ignore-daemonsets
# on the node, after the package repository points to the new minor version:
apt-mark unhold kubeadm kubelet kubectl
apt-get update && apt-get install -y kubeadm='1.37.x-*'
kubeadm upgrade node
apt-get install -y kubelet='1.37.x-*' kubectl='1.37.x-*'
apt-mark hold kubeadm kubelet kubectl
systemctl daemon-reload && systemctl restart kubelet
# back on the control plane:
k uncordon NODE
```

## System Hardening (10%)

**What listens on a port, and which service is it:**

```bash
ss -tlnp
systemctl status PID
systemctl disable --now NAME
```

**AppArmor** (*not in the exams*). Load the profile on the node, then name it in the pod. The name is the one inside the file, not the file name:

```bash
apparmor_parser -q /etc/apparmor.d/deny-write
aa-status | grep deny-write
```

```yaml
securityContext:
  appArmorProfile:
    type: Localhost
    localhostProfile: deny-write
```

**seccomp.** The path is relative to `/var/lib/kubelet/seccomp`:

```yaml
securityContext:
  seccompProfile:
    type: Localhost
    localhostProfile: profiles/no-mkdir.json
```

## Minimize Microservice Vulnerabilities (20%)

**Pod Security Standards:**

```bash
k label ns payments \
  pod-security.kubernetes.io/enforce=baseline \
  pod-security.kubernetes.io/warn=restricted \
  pod-security.kubernetes.io/audit=restricted
```

Labels do not stop pods that already run. A Deployment that breaks the rules exists, but its ReplicaSet creates no pods: read `k describe rs`.

**Read a Secret straight from etcd:**

```bash
ETCDCTL_API=3 etcdctl --cacert=/etc/kubernetes/pki/etcd/ca.crt \
  --cert=/etc/kubernetes/pki/etcd/server.crt --key=/etc/kubernetes/pki/etcd/server.key \
  get /registry/secrets/vault/root-token | hexdump -C
```

**gVisor** (*not in the exams*). RuntimeClass with `handler: runsc`, and `runtimeClassName` in the pod. Check with `k exec POD -- dmesg`: it shows gVisor.

**Pod-to-pod encryption** (*not in the exams*). Istio, strict mTLS for one namespace:

```yaml
apiVersion: security.istio.io/v1
kind: PeerAuthentication
metadata:
  name: default
  namespace: payments
spec:
  mtls:
    mode: STRICT
```

Cilium with WireGuard:

```bash
cilium upgrade --reuse-values --set encryption.enabled=true --set encryption.type=wireguard
k -n kube-system rollout restart ds/cilium
k -n kube-system exec ds/cilium -- cilium-dbg encrypt status
```

## Supply Chain Security (20%)

**Images:**

```bash
trivy image --severity HIGH,CRITICAL IMAGE
trivy image --format spdx-json --output sbom.json IMAGE
bom generate --image IMAGE --format json --output sbom.json
```

**Static analysis** (*not in the exams*):

```bash
kubesec scan pod.yaml
kube-linter lint deploy.yaml
```

**ImagePolicyWebhook** (*not in the exams*). Set `--enable-admission-plugins=NodeRestriction,ImagePolicyWebhook` and `--admission-control-config-file`, and mount the directory in the API server pod:

```yaml
apiVersion: apiserver.config.k8s.io/v1
kind: AdmissionConfiguration
plugins:
  - name: ImagePolicyWebhook
    configuration:
      imagePolicy:
        kubeConfigFile: /etc/kubernetes/admission/kubeconfig.yaml
        allowTTL: 50
        denyTTL: 50
        retryBackoff: 500
        defaultAllow: false   # reject images when the webhook is down
```

In the kubeconfig, `cluster.server` is the address of the webhook, and `user` is the client certificate of the API server.

## Monitoring, Logging and Runtime Security (20%)

**Falco** (*not in the exams*). Put changes in `/etc/falco/falco_rules.local.yaml`, not in `falco_rules.yaml`:

```yaml
- rule: Shell in a container
  desc: A shell started in a container
  condition: spawned_process and container and proc.name in (bash, sh)
  output: "Shell (user=%user.name container=%container.name cmd=%proc.cmdline)"
  priority: WARNING
```

Change one part of an existing rule with `override`:

```yaml
- rule: Terminal shell in container
  priority: CRITICAL
  override:
    priority: replace
```

```bash
falco --validate /etc/falco/falco_rules.local.yaml
journalctl -u 'falco*' -f
```

**From a process on a node to its pod:**

```bash
cat /proc/PID/cgroup          # contains the container ID
crictl ps --no-trunc | grep CONTAINER_ID
crictl inspect CONTAINER_ID | jq '.status.labels'
```

**Audit policy.** The first rule that matches wins, so specific rules go first. Levels: `None`, `Metadata`, `Request`, `RequestResponse`. Never log Secrets above `Metadata`, because the log would contain their values.
