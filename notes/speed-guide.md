# Speed guide

The exam gives you 2 hours for 15 to 20 tasks, so about 6 to 8 minutes per task. If you know the topics, speed decides.

## Edit, generate, copy or remember

- The resource exists: **edit** it.
- It is new and simple: **generate** it with `kubectl`.
- It is new and complex: **copy** an example from the documentation.
- You need it in many tasks: **know it by heart**.

| Task | Fastest way |
|---|---|
| Pod, Deployment | generate the YAML, then edit |
| ServiceAccount, Role, RoleBinding | `kubectl create`, no YAML |
| Pod Security Standards | `kubectl label` |
| Security context | by heart |
| NetworkPolicy, Ingress, audit policy | copy from the documentation |
| Istio, Cilium, Falco | copy from the documentation |
| AppArmor, seccomp | load the given profile, then set the field |

## Commands

```bash
export do="--dry-run=client -o yaml"
k run nginx --image=nginx $do >pod.yaml
k create deploy web --image=nginx $do >deploy.yaml

k create sa reader -n dev
k create role pod-reader --verb=get,list,watch --resource=pods -n dev
k create rolebinding pod-reader --role=pod-reader --serviceaccount=dev:reader -n dev
k auth can-i list pods -n dev --as=system:serviceaccount:dev:reader

k explain pod.spec.containers.securityContext
k apply -f pod.yaml --dry-run=server
```

Read a client certificate from a kubeconfig. `--raw` shows the data instead of `DATA+OMITTED`, and `base64 -d` decodes it:

```bash
k config view --raw -o jsonpath='{.users[?(@.name=="NAME")].user.client-certificate-data}' | base64 -d
```

## The security context to know by heart

```yaml
spec:
  automountServiceAccountToken: false
  securityContext:                     # pod
    runAsNonRoot: true
    runAsUser: 1000
    seccompProfile:
      type: RuntimeDefault
  containers:
    - name: app
      image: busybox:1.37
      command: [sleep, "3600"]
      securityContext:                 # container
        allowPrivilegeEscalation: false
        readOnlyRootFilesystem: true
        capabilities:
          drop: [ALL]
```

`capabilities`, `allowPrivilegeEscalation`, `readOnlyRootFilesystem` and `privileged` exist only on the container.

## Vim

| Keys | Action |
|---|---|
| `:set paste` | paste YAML without extra indentation |
| `gg`, `G` | first line, last line |
| `/text`, then `n` | search, next match |
| `dd`, `5dd` | delete one line, five lines |
| `yy`, `p` | copy a line, paste it |
| `V`, then `>` or `<` | select lines, then indent or unindent |
| `u` | undo |
| `:%s/old/new/g` | replace everywhere |
| `:wq`, `:q!` | save and quit, quit without saving |

In the remote desktop, paste into the terminal with `Ctrl+Shift+V`, also on a Mac.

## During the exam

- Read which host and namespace the task names before you type.
- Use the links in the Quick Reference box of the task first.
- Stuck for a few minutes without progress: flag the task and go on.
- Copy a static pod manifest to another directory before you edit it. Not to a second file in `/etc/kubernetes/manifests`, because the kubelet runs that too.
- After a change to the API server, wait until `k get --raw /readyz` says `ok`. If it stays down, read `/var/log/pods/kube-system_kube-apiserver*/` or use `crictl ps -a` and `crictl logs`.
- Keep the last 15 minutes to check your answers.
