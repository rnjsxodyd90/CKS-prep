# Practice exam 2

60 minutes, 10 tasks, 5% each. Together with [exam 1](../exam-1/questions.md) it makes a full 120-minute exam. Pass mark: 67%.

```bash
bash scripts/cluster.sh up
bash exams/exam-2/setup.sh
kubectl config use-context kind-cks-prep
# solve the tasks, then:
bash exams/exam-2/score.sh
```

- Files you need, and files you write, are in `work/exam-2/`, from the root of this repository.
- Open a shell on a node with `docker exec -it cks-prep-control-plane bash` or `docker exec -it cks-prep-worker bash`. In the real exam you use `ssh`.
- Task 7 needs [bom](https://github.com/kubernetes-sigs/bom) or [Trivy](https://trivy.dev/) on your machine.
- To repeat this exam after task 4, run `bash scripts/cluster.sh recreate` first.

## Task 1: kubelet

*Cluster Setup*

A CIS benchmark scan reports the kubelet on `cks-prep-worker`. Fix its configuration in `/var/lib/kubelet/config.yaml`:

1. No anonymous access.
2. The API server decides on authorization.
3. The read-only port is off.

The node must be `Ready` afterwards.

## Task 2: Anonymous access to the API server

*Cluster Hardening*

Anyone who can reach the API server can read most of the cluster without logging in.

1. Find and delete the ClusterRoleBinding that allows this.
2. Allow anonymous requests only to `/livez`, `/readyz` and `/healthz`. Use an AuthenticationConfiguration at `/etc/kubernetes/auth/config.yaml` on the control plane node.

## Task 3: Unneeded service on the node

*System Hardening*

Something on `cks-prep-worker` listens on TCP port 7777, and nobody needs it. Find the systemd service, stop it, and remove its unit file and its program.

## Task 4: Encryption at rest

*Minimize Microservice Vulnerabilities*

1. Encrypt Secrets in etcd with the `secretbox` provider. The configuration file is `/etc/kubernetes/enc/config.yaml` on the control plane node, and only root may read it.
2. Secrets that are not encrypted yet must stay readable.
3. Make sure that Secret `root-token` in namespace `vault` is encrypted in etcd.

## Task 5: Secrets as files

*Minimize Microservice Vulnerabilities*

Deployment `sender` in namespace `mailer` gets a password from Secret `smtp` through an environment variable. Remove the variable, and mount the password read-only at `/etc/smtp/password`.

## Task 6: RuntimeClass

*Minimize Microservice Vulnerabilities*

containerd on the nodes has an extra runtime handler named `test-handler`.

1. Create RuntimeClass `sandboxed` for it.
2. Make Deployment `runner` in namespace `untrusted` use the RuntimeClass.

In a real cluster the handler would be `runsc` (gVisor) or `kata`. In kind, `test-handler` is runc under another name, so the pod starts, but it gets no extra isolation.

## Task 7: SBOM

*Supply Chain Security*

One of the three Deployments in namespace `catalog` uses an image that contains the package `apk-tools`.

1. Find it with an SBOM.
2. Save the SBOM of that image as SPDX JSON in `work/exam-2/sbom.json`.
3. Scale that Deployment to 0. Leave the other two running.

## Task 8: Image digest

*Supply Chain Security*

Deployment `gateway` in namespace `release` uses the tag `agnhost:2.53`. Pin it to the digest of the same image, so that a moved tag cannot change what runs.

## Task 9: Audit log investigation

*Monitoring, Logging and Runtime Security*

`work/exam-2/audit.log` is an audit log. Somebody from outside the pod network successfully listed the Secrets in namespace `treasury`.

1. Write the user and the source address to `work/exam-2/finding.txt`, in this form:

   ```text
   user=<username>
   ip=<address>
   ```

2. Take away this user's access to Secrets in `treasury`. Other users must keep theirs.

## Task 10: Compromised workload

*Monitoring, Logging and Runtime Security*

In namespace `batch-jobs` there are three Deployments. All of them should run only `/agnhost pause`. One of them also runs a program that is not part of the image.

1. Find it, and save the process list of the container to `work/exam-2/evidence.txt`. Do this first: the evidence is gone when the pod stops.
2. Scale that Deployment to 0. Leave the other two running.
