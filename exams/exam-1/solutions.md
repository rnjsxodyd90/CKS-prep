# Solutions of practice exam 1

The files in [solutions/](solutions) are the ones that CI applies and scores. `k` is `kubectl`.

## Task 1: Network policies

[01-network-policies.yaml](solutions/01-network-policies.yaml)

Three policies: `default-deny` for all pods, one for `api` and one for `db`. Policies add up, so `api` and `db` keep the default deny for everything that is not listed.

- `namespaceSelector` and `podSelector` are in **one** list item. With a dash before `podSelector` the rule means "any pod in `storefront`, or `app=web` in `orders`".
- `default-deny` also blocks DNS. Without the port 53 rule, `api` cannot resolve `db`.
- The traffic from `api` to `db` needs two rules: egress on `api` and ingress on `db`.

## Task 2: Ingress with TLS

[02-ingress.yaml](solutions/02-ingress.yaml)

```bash
k -n portal create secret tls portal-tls --cert=work/exam-1/tls.crt --key=work/exam-1/tls.key
k apply -f exams/exam-1/solutions/02-ingress.yaml
```

Without YAML: `k -n portal create ingress portal --class=nginx --rule="portal.cks.local/*=portal:80,tls=portal-tls"`.

## Task 3: Least-privilege RBAC

```bash
k delete clusterrolebinding deployer-admin
k -n ci create role deployer --verb=get,list,create,update,patch --resource=deployments.apps
k -n ci create rolebinding deployer --role=deployer --serviceaccount=ci:deployer
k auth can-i --list -n ci --as=system:serviceaccount:ci:deployer
```

## Task 4: ServiceAccount tokens

[04-exporter.yaml](solutions/04-exporter.yaml)

`automountServiceAccountToken: false` stops only the automatic token. The projected volume is explicit, so the pod still gets that one. The kubelet renews it before it expires.

## Task 5: seccomp

[05-builder.yaml](solutions/05-builder.yaml)

```bash
docker exec cks-prep-worker mkdir -p /var/lib/kubelet/seccomp/profiles
docker cp work/exam-1/no-mkdir.json cks-prep-worker:/var/lib/kubelet/seccomp/profiles/
k apply -f exams/exam-1/solutions/05-builder.yaml
```

`localhostProfile` is relative to `/var/lib/kubelet/seccomp`. If the file is missing, the pod stops at `CreateContainerError`.

## Task 6: Pod Security Standards

[06-cart.yaml](solutions/06-cart.yaml)

```bash
k label ns checkout pod-security.kubernetes.io/enforce=restricted
k apply -f exams/exam-1/solutions/06-cart.yaml
k -n checkout rollout status deploy/cart
```

`restricted` needs `runAsNonRoot`, a seccomp profile, `allowPrivilegeEscalation: false` and `drop: [ALL]`. The image runs as root, so it also needs `runAsUser`. The label prints a warning with every rule that running pods break, which is a useful checklist.

## Task 7: Dockerfile

[07-Dockerfile](solutions/07-Dockerfile)

A password in `ENV` stays in the image, even if a later layer removes it. Give it to the container at runtime from a Secret. `scratch` has no users file, so the user must be a number. Kubernetes also needs a number to check `runAsNonRoot`.

## Task 8: Permitted registries

[08-approved-registries.yaml](solutions/08-approved-registries.yaml)

- `initContainers` is optional, so test it with `has()` first. Otherwise the expression fails for every pod without init containers.
- The slash at the end of `registry.k8s.io/` matters: without it, `registry.k8s.io.example.com` passes too.
- The binding decides where the policy applies. Without a binding, the policy does nothing.

## Task 9: Audit logging

[09-audit-policy.yaml](solutions/09-audit-policy.yaml)

Save the policy as `/etc/kubernetes/audit/policy.yaml` on the control plane node. Then add this to `/etc/kubernetes/manifests/kube-apiserver.yaml`:

```yaml
spec:
  containers:
    - command:
        - --audit-policy-file=/etc/kubernetes/audit/policy.yaml
        - --audit-log-path=/var/log/kubernetes/audit/audit.log
        - --audit-log-maxage=7
        - --audit-log-maxbackup=2
        - --audit-log-maxsize=50
      volumeMounts:
        - name: audit-policy
          mountPath: /etc/kubernetes/audit
          readOnly: true
        - name: audit-log
          mountPath: /var/log/kubernetes/audit
  volumes:
    - name: audit-policy
      hostPath:
        path: /etc/kubernetes/audit
        type: DirectoryOrCreate
    - name: audit-log
      hostPath:
        path: /var/log/kubernetes/audit
        type: DirectoryOrCreate
```

The API server runs in a pod, so it only sees files that are mounted. A forgotten mount is the usual reason that it does not come back. The first matching rule wins, so `level: None` is the last one.

## Task 10: Immutable container

[10-thumbnailer.patch.yaml](solutions/10-thumbnailer.patch.yaml)

```bash
k -n media patch deploy thumbnailer --patch-file exams/exam-1/solutions/10-thumbnailer.patch.yaml
```

`readOnlyRootFilesystem` does not apply to volumes, so an `emptyDir` on `/cache` keeps the app working.
