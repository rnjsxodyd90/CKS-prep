# Warm-up

5 questions, 22 minutes, no cluster needed. Write the answers down before you open them.

## Question 1: Pod hardening (5 minutes)

```yaml
apiVersion: v1
kind: Pod
metadata:
  name: payment-api
  namespace: production
spec:
  containers:
    - name: api
      image: busybox:1.37
      command: ["sleep", "3600"]
```

Change the manifest so that the pod:

- runs as user ID 1000, and can never run as root
- cannot escalate privileges
- has a read-only root filesystem
- has no Linux capabilities
- uses the default seccomp profile of the runtime
- gets no ServiceAccount token

Keep the image and the command.

<details>
<summary>Answer</summary>

```yaml
apiVersion: v1
kind: Pod
metadata:
  name: payment-api
  namespace: production
spec:
  automountServiceAccountToken: false
  securityContext:
    runAsNonRoot: true
    runAsUser: 1000
    seccompProfile:
      type: RuntimeDefault
  containers:
    - name: api
      image: busybox:1.37
      command: ["sleep", "3600"]
      securityContext:
        allowPrivilegeEscalation: false
        readOnlyRootFilesystem: true
        capabilities:
          drop: [ALL]
```

</details>

## Question 2: NetworkPolicy (7 minutes)

| Namespace | Pod label |
|---|---|
| `frontend` | `app=web` |
| `backend` | `app=api` |
| `backend` | `app=database` |

Create the NetworkPolicy `api-protection`. It applies only to `app=api` in `backend`, and accepts traffic only from `app=web` in `frontend`, on TCP 8080. Outgoing traffic stays as it is.

<details>
<summary>Answer</summary>

```yaml
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: api-protection
  namespace: backend
spec:
  podSelector:
    matchLabels:
      app: api
  policyTypes: [Ingress]
  ingress:
    - from:
        - namespaceSelector:
            matchLabels:
              kubernetes.io/metadata.name: frontend
          podSelector:
            matchLabels:
              app: web
      ports:
        - protocol: TCP
          port: 8080
```

Two common mistakes: a dash before `podSelector` makes the selectors OR instead of AND, and `Egress` in `policyTypes` blocks all outgoing traffic.

</details>

## Question 3: RBAC (4 minutes)

In namespace `monitoring`, create ServiceAccount `log-reader`. It may get and list pods and read their logs, only in this namespace. It may do nothing else.

<details>
<summary>Answer</summary>

```bash
k -n monitoring create sa log-reader
k -n monitoring create role log-reader --verb=get,list --resource=pods
k -n monitoring create role log-reader-logs --verb=get --resource=pods/log
k -n monitoring create rolebinding log-reader --role=log-reader --serviceaccount=monitoring:log-reader
k -n monitoring create rolebinding log-reader-logs --role=log-reader-logs --serviceaccount=monitoring:log-reader
```

`kubectl create role` gives all resources the same verbs, so two Roles keep it exact. One Role with two rules in YAML is just as good. Logs are the subresource `pods/log`: access to `pods` does not include them.

</details>

## Question 4: Pod Security Standards (3 minutes)

For namespace `payments`: enforce `baseline`, and warn and audit on `restricted`. Use one command.

<details>
<summary>Answer</summary>

```bash
k label ns payments \
  pod-security.kubernetes.io/enforce=baseline \
  pod-security.kubernetes.io/warn=restricted \
  pod-security.kubernetes.io/audit=restricted
```

</details>

## Question 5: Security context fields (3 minutes)

What does each field do, and does one of them imply another?

`runAsNonRoot: true`, `runAsUser: 1000`, `allowPrivilegeEscalation: false`, `readOnlyRootFilesystem: true`

<details>
<summary>Answer</summary>

- `runAsNonRoot: true` is a check. The kubelet refuses to start the container if its user is root. It does not choose a user.
- `runAsUser: 1000` chooses the user. Without `runAsNonRoot`, somebody can later change it to 0.
- `allowPrivilegeEscalation: false` sets `no_new_privs`, so a setuid program such as `sudo` gives no extra rights. A container that starts as root is still root.
- `readOnlyRootFilesystem: true` blocks writes to the image filesystem. Mounted volumes stay writable.

None of them implies another, so set all four.

</details>
