# CKS prep

[![CI](https://github.com/rnjsxodyd90/CKS-prep/actions/workflows/ci.yml/badge.svg)](https://github.com/rnjsxodyd90/CKS-prep/actions/workflows/ci.yml)

Practice exams and notes for the [Certified Kubernetes Security Specialist (CKS)](https://training.linuxfoundation.org/certification/certified-kubernetes-security-specialist/) exam. I passed it in December 2026.

The exams run on a local [kind](https://kind.sigs.k8s.io/) cluster with Kubernetes 1.37. A script breaks the cluster, you fix it, and a second script scores the result.

> The tasks are original. They are not questions from the real exam or from killer.sh: the [certification agreement](https://docs.linuxfoundation.org/tc-docs/certification/lf-cert-agreement) does not allow sharing those. This project has no connection to the Linux Foundation or the CNCF.

## Quick start

You need Docker, [kind](https://kind.sigs.k8s.io/docs/user/quick-start/#installation) 0.33, kubectl, jq and openssl. Exam 2 also needs [bom](https://github.com/kubernetes-sigs/bom) or [Trivy](https://trivy.dev/).

```bash
git clone https://github.com/rnjsxodyd90/CKS-prep.git && cd CKS-prep
bash scripts/cluster.sh up
bash exams/exam-1/setup.sh      # creates the tasks
# solve exams/exam-1/questions.md
bash exams/exam-1/score.sh      # shows what is right and what is missing
```

`setup.sh` starts an exam again from the beginning. `bash scripts/cluster.sh down` deletes the cluster. The scripts only touch the kind cluster `cks-prep` and the folder `work/`.

## Practice exams

| Exam | Time | Questions | Solutions |
|---|---|---|---|
| Warm-up, no cluster needed | 22 min | [5 questions](exams/warm-up.md) | in the same file |
| Exam 1 | 60 min | [10 tasks](exams/exam-1/questions.md) | [solutions](exams/exam-1/solutions.md) |
| Exam 2 | 60 min | [10 tasks](exams/exam-2/questions.md) | [solutions](exams/exam-2/solutions.md) |

Do exams 1 and 2 in a row for a full 120-minute exam. Every task counts for 5%, so the domains have the same weights as in the [curriculum](https://github.com/cncf/curriculum):

| Domain | Weight | Exam 1 | Exam 2 |
|---|---|---|---|
| Cluster Setup | 15% | 1, 2 | 1 |
| Cluster Hardening | 15% | 3, 4 | 2 |
| System Hardening | 10% | 5 | 3 |
| Minimize Microservice Vulnerabilities | 20% | 6 | 4, 5, 6 |
| Supply Chain Security | 20% | 7, 8 | 7, 8 |
| Monitoring, Logging and Runtime Security | 20% | 9, 10 | 9, 10 |

CI runs both exams on a new cluster: the unsolved exam has to fail, and the solutions have to score 100%.

## Notes

- [Speed guide](notes/speed-guide.md): what to generate, what to copy, what to know by heart, and Vim.
- [Cheat sheet](notes/cheat-sheet.md): commands and YAML per domain. It also covers what the practice exams leave out: AppArmor, gVisor, Falco, ImagePolicyWebhook, Istio, Cilium and cluster upgrades.

## The book

I also wrote [Break and Fix](https://leanpub.com/breakandfix), a paid workbook with 32 other labs. Each lab starts with a broken cluster, and a script checks your fix.

Two of the labs are free to run:

```bash
curl -LO https://github.com/rnjsxodyd90/CKS-prep/raw/main/break-and-fix-sample.sh
bash break-and-fix-sample.sh
cd break-and-fix-sample
bash lab.sh up
bash lab.sh start 6
```

## Other practice

- [killer.sh](https://killer.sh/cks): two simulator sessions come with the exam registration.
- [Killercoda CKS scenarios](https://killercoda.com/killer-shell-cks): free, in the browser.
- [ViktorUJ/cks](https://github.com/ViktorUJ/cks) and [cschindlbeck/cks-dojo](https://github.com/cschindlbeck/cks-dojo): the projects that gave me the idea for this layout. No tasks or code are copied from them.

## License

[MIT](LICENSE), except `break-and-fix-sample.sh`. You may use and share that file unchanged.
