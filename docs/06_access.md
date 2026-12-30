# Access

What a session can reach, with which credential, and the risks accepted with it. Procedures are in
[runbooks/06_access.md](runbooks/06_access.md).

## Credentials

| Credential | Secret | Grants |
|---|---|---|
| Classic GitHub PAT of your account | `claudetainer-github` | every repo of your account and of your organizations, with admin rights on the ones you own: `repo`, `workflow`, `read:org`, `read:packages` |
| SSH signing key | `claudetainer-signing-key` | signs commits as you. Registered on GitHub as a signing key only |
| Claude login | `claudetainer-claude-login` | the Max subscription, see [04_login.md](04_login.md) |
| ServiceAccount `claudetainer` | none, projected token | cluster-admin |
| ServiceAccount `claudetainer-scheduled-session` | none, projected token | get the claudetainer Deployment and pods, exec into them |
| ServiceAccount `claudetainer-sweep` | none, projected token | get the claudetainer Deployment and pods, exec into them |
| talosconfig with `os:reader` | `claudetainer-talosconfig` | reads node state, services and logs. Changes nothing |
| Context7 API key | `claudetainer-context7`, optional | a higher rate limit for the context7 plugin |

Commits carry the identity `Yama <10947332+yama6a@users.noreply.github.com>`. PRs show you as the author.

## Network

Cilium runs with `policyAuditMode: true`. Every policy below only logs a would-be drop until that changes.

| Policy | Ingress | Egress |
|---|---|---|
| `claudetainer` | vmagent on port 9100 | DNS, the internet on any port, the API server, every pod, the nodes on port 50000 |
| `claudetainer-scratch-wipe` | none | DNS, the API server |
| `claudetainer-scheduled-session` | none | DNS, the API server |
| `claudetainer-sweep` | none | DNS, the API server |
| `claudetainer-scratch` | from claudetainer and from other scratch pods | DNS, the internet, other scratch pods |

## Jobs and experiments

Sessions run heavy commands as Jobs and deploy experiments in their own namespace, `claudetainer`. A scratch pod
is one with the label `claudetainer/scratch: "true"`. The operator's Claude config tells sessions to set that
label and the PriorityClass `claudetainer-job`. Nothing enforces it: cluster-admin reaches every namespace.

- **Job pod on the sessions' node.** It mounts the workspace and cache volumes next to the sessions' pod, so it
  needs no copy of the code and no cold cache. Both volumes are ReadWriteOnce, which allows any number of pods on
  one node.
- **Quota.** A ResourceQuota scoped to the PriorityClass caps memory, CPU and pods of scratch pods only. The
  sessions' pod has no PriorityClass, so the quota never counts it.
- **PriorityClass.** Its value is below 0 and its `preemptionPolicy` is `Never`. A scratch pod never evicts
  another pod, and the scheduler evicts scratch pods first.

The CronJob `claudetainer-scratch-wipe` deletes every scratch object older than 7 days, and every finished scratch
pod at any age. A finished pod is never ready again, so it fires the cluster's pod-not-ready alert until someone
deletes it. The wipe selects by the label only, so it never touches the sessions' pod. It also skips objects
Argo CD manages and objects with an owner, which garbage collection removes.

## Decisions

- **Your own account, a classic PAT.** No second account or GitHub App to run, and one token covers your repos and
  your organizations' repos. A fine-grained token reaches one owner only. Cost: the token can change settings and
  branch protection of every repo you own, and you cannot approve a session's PR yourself.
- **A dedicated signing key.** Your laptop key never leaves the laptop. Revoke the pod's key on GitHub if it
  leaks.
- **cluster-admin.** Sessions can debug and fix anything. Cost: see the risks below.
- **Talos read-only.** Enough to read logs and node state. A reader certificate cannot change a node.
- **Egress to the internet on every port.** Tasks fetch from arbitrary hosts. Cost: every LAN host outside the
  cluster is reachable too, the NAS and the router included.
- **The Context7 key through a headersHelper, not an environment variable.** Secrets stay files, so the key never
  reaches the environment of Bash commands. The Secret is optional: the pod starts without it.

## Accepted risks

A session runs in bypass mode, so a prompt injection in a cloned repo or a fetched page runs with every credential
above. It can:

- act as cluster admin, and delete volumes whose data Argo CD cannot restore.
- push to the GitOps repo's main, which needs no PR and no review. Argo CD applies it to the cluster.
- push a branch whose workflow reads organization secrets such as DEPLOY_APP_PRIVATE_KEY.
- change the settings and branch protection of every repo you own.
- reach Argo CD's API, which grants admin to anonymous callers inside the cluster.
- read or change every other session's folder, since all sessions run as one user.

Exec into the claudetainer pod gives a shell with every credential above. Only the scheduled-session and sweep
ServiceAccounts hold that right outside the pod, and only CronJob pods in the claudetainer namespace use them.
