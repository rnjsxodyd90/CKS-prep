# Practice exam 1

60 minutes, 10 tasks, 5% each. Together with [exam 2](../exam-2/questions.md) it makes a full 120-minute exam. Pass mark: 67%.

```bash
bash scripts/cluster.sh up
bash exams/exam-1/setup.sh
kubectl config use-context kind-cks-prep
# solve the tasks, then:
bash exams/exam-1/score.sh
```

- Files you need are in `work/exam-1/`, from the root of this repository.
- Open a shell on a node with `docker exec -it cks-prep-control-plane bash` or `docker exec -it cks-prep-worker bash`. In the real exam you use `ssh`.
- Use only the [documentation that is allowed in the exam](https://docs.linuxfoundation.org/tc-docs/certification/certification-resources-allowed#certified-kubernetes-security-specialist-cks).

## Task 1: Network policies

*Cluster Setup*

The namespaces `orders` and `storefront` have no network policies. All pods listen on TCP 8080. In `orders`:

1. Create a policy `default-deny` that blocks all incoming and outgoing traffic of every pod.
2. Let only pods with `app=web` in `storefront` reach pods with `app=api`, on TCP 8080.
3. Let `app=api` reach `app=db` on TCP 8080, and make sure `app=db` accepts it.
4. Let `app=api` resolve names through the cluster DNS.

Nothing else may become reachable. Do not change the pods or `storefront`.

## Task 2: Ingress with TLS

*Cluster Setup*

In namespace `portal`:

1. Create the TLS Secret `portal-tls` from `work/exam-1/tls.crt` and `work/exam-1/tls.key`.
2. Create the Ingress `portal` with class `nginx`. It serves `portal.cks.local` over HTTPS with that Secret, and sends all paths to Service `portal`, port 80.

No ingress controller runs in this cluster. The score is based on the objects.

## Task 3: Least-privilege RBAC

*Cluster Hardening*

ServiceAccount `deployer` in namespace `ci` is bound to `cluster-admin` through the ClusterRoleBinding `deployer-admin`.

1. Remove that access.
2. Let `deployer` get, list, create, update and patch Deployments in `ci`, and nothing else. Name the Role and the RoleBinding `deployer`.

## Task 4: ServiceAccount tokens

*Cluster Hardening*

Deployment `exporter` in namespace `reports` runs with the `default` ServiceAccount and its token.

1. Create ServiceAccount `exporter`. Pods that use it must not get a token automatically.
2. Make the Deployment use it.
3. Mount a token at `/var/run/secrets/tokens/api-token` with audience `reports-api` that expires after 3600 seconds.

## Task 5: seccomp

*System Hardening*

`work/exam-1/no-mkdir.json` is a seccomp profile that blocks `mkdir`.

1. Install it on node `cks-prep-worker` as `profiles/no-mkdir.json`, relative to the seccomp directory of the kubelet.
2. Change `work/exam-1/builder.yaml` so that the pod uses this profile, and create the pod.

## Task 6: Pod Security Standards

*Minimize Microservice Vulnerabilities*

1. Make namespace `checkout` enforce the `restricted` Pod Security Standard.
2. Change Deployment `cart` so that it complies and rolls out. Keep the image and the arguments.

## Task 7: Dockerfile

*Supply Chain Security*

Fix the security problems in `work/exam-1/Dockerfile`:

1. Fixed image tags, no `latest`.
2. A separate final stage that holds only the binary.
3. No password in the image, and no packages that the build does not need.
4. The final stage runs as a numeric non-root user.

Keep the entrypoint `["/app"]`. You do not have to build the image.

## Task 8: Permitted registries

*Supply Chain Security*

Create a ValidatingAdmissionPolicy and its binding, both named `approved-registries`:

1. In namespaces with the label `registry-policy=enforced`, reject pods with an image that does not start with `registry.k8s.io/`.
2. Check containers and init containers.
3. Other namespaces must not be affected.

Namespace `platform` has the label.

## Task 9: Audit logging

*Monitoring, Logging and Runtime Security*

Turn on audit logging in the API server:

1. The policy is `/etc/kubernetes/audit/policy.yaml` on the control plane node.
2. Log Secrets and ConfigMaps at level `Metadata`.
3. Log the creation and deletion of pods in namespace `billing` at level `RequestResponse`.
4. Log nothing else, and leave out the stage `RequestReceived`.
5. Write to `/var/log/kubernetes/audit/audit.log`. Keep files for 7 days, with at most 2 old files of 50 MB each.

## Task 10: Immutable container

*Monitoring, Logging and Runtime Security*

Deployment `thumbnailer` in namespace `media` writes to `/cache`. Make its root filesystem read-only. The app must keep working, and `/cache` must be the only place it can write to. Do not change the command.
