# pollstack-gitops

Deployment configuration for [pollstack](https://github.com/huss2003/pollstack), a two-option poll that runs as five containers, managed the GitOps way with Helm and Argo CD.

GitOps here means this repository is the only description of what should run in the cluster: nobody runs `kubectl apply` or `helm upgrade` against an environment. Argo CD runs inside the cluster, compares it with this repository, and a release is a commit that changes an image tag.

```mermaid
flowchart LR
    dev([Developer]) -->|push to main| ci[pollstack CI]
    ci -->|publish image<br/>tagged with commit SHA| ghcr[(GHCR)]
    dev -->|run promote workflow<br/>with that tag| pr[Pull request<br/>changes image.tag]
    pr -->|review + merge| git[(this repo<br/>main)]
    git -->|watched by| argo[Argo CD]
    argo -->|auto-sync| devns[pollstack-dev]
    argo -->|manual sync| prodns[pollstack-prod]
    ghcr -.->|image pull| devns
    ghcr -.->|image pull| prodns
```

## Layout

| Path | Purpose |
| --- | --- |
| `charts/pollstack/` | Helm chart for the whole app: vote, result, worker, Redis, Postgres. |
| `environments/dev/values.yaml` | dev overrides: one replica each, `latest` image. |
| `environments/prod/values.yaml` | prod overrides: more replicas, image pinned to a commit SHA. |
| `argocd/root.yaml` | Root "app of apps". The only manifest applied by hand, and the only place the repository URL is set. |
| `argocd/apps/` | Small chart rendered by the root app: the `pollstack` AppProject and one Application per environment. |
| `scripts/bootstrap.sh` | Creates a kind cluster, installs Argo CD, applies the root app. |
| `scripts/teardown.sh` | Deletes the kind cluster. |
| `.github/workflows/validate.yml` | Lints and schema-checks everything on each push and pull request. |
| `.github/workflows/promote.yml` | Opens a pull request that pins prod to a new image tag. |

## Bootstrap on kind

Needs `kind`, `kubectl`, `openssl` and a running Docker daemon. The three pollstack images must be pullable from GHCR without credentials.

1. Fork or copy this repository and push it to GitHub.
2. In `argocd/root.yaml`, replace `https://github.com/OWNER/pollstack-gitops.git` with your repository URL. Commit and push. The script refuses to run while the placeholder is still there.
3. Run:

   ```bash
   ./scripts/bootstrap.sh
   ```

The script installs Argo CD v3.6.7 from the upstream install manifest, creates the `pollstack-dev` and `pollstack-prod` namespaces with a `pollstack-db` Secret in each (a random password unless `POSTGRES_PASSWORD` is set), and applies the root app. It ends by printing the commands for the admin password and for port-forwarding the Argo CD UI and the dev app.

From there Argo CD creates the project and both Applications. dev syncs on its own. prod shows as `OutOfSync` until someone syncs it.

Remove everything with `./scripts/teardown.sh`.

## Promoting to prod

1. pollstack CI publishes each image to GHCR tagged with the commit SHA.
2. Run the **promote to prod** workflow (Actions tab, or `gh workflow run promote.yml -f tag=<sha>`).
3. The workflow sets `image.tag` in `environments/prod/values.yaml` with `yq`, pushes a `promote/prod-<tag>` branch and opens a pull request.
4. Review and merge. Argo CD marks `pollstack-prod` as `OutOfSync`.
5. Sync `pollstack-prod` from the UI or with `argocd app sync pollstack-prod`.

Rolling back is reverting that commit and syncing again.

The workflow needs the repository setting *Settings > Actions > General > Allow GitHub Actions to create and approve pull requests*.

## Using the chart without Argo CD

```bash
helm install pollstack charts/pollstack \
  --namespace pollstack --create-namespace \
  --set postgres.password="$(openssl rand -hex 24)"
```

`postgres.password` has no default. Override it at install and never commit it; the chart refuses to render without it unless `postgres.existingSecret` names a Secret that is already in the namespace.

## Design decisions

- **One chart, one values file per environment.** The environments differ only in data, so the differences are readable in a single small diff.
- **App of apps.** One hand-applied manifest bootstraps the project and every environment, and adding an environment is a pull request.
- **Repository URL set once.** `argocd/root.yaml` passes it to the child Applications as a Helm parameter, so a fork changes one line.
- **dev auto-syncs with prune and self-heal.** Manual changes in dev are reverted, which keeps Git honest.
- **prod syncs manually.** A merge records the decision; a person still chooses the moment.
- **prod pins a commit SHA.** `latest` moves, so it cannot be reviewed or rolled back.
- **Promotion by pull request.** The change to prod gets a reviewer and a history entry before it reaches the cluster.
- **Password outside Git.** In the Argo CD flow the chart reads an existing Secret that the bootstrap script creates in the cluster.
- **Non-root everywhere.** App containers run as uid 10001, Redis and Postgres as their image users; all drop every capability and forbid privilege escalation.
- **Readiness on `/healthz`, liveness on TCP.** `/healthz` checks the backing store, so using it for liveness would restart healthy pods during a Redis or Postgres outage.
- **No probes on the worker.** It serves no port; it retries its connections and the Deployment restarts it if it exits.
- **Postgres as a StatefulSet with a volume claim, Redis with none.** Votes must survive a restart; the queue is transient.
- **Requests and limits on every container.** The scheduler can place pods and one service cannot starve the others.

## Credit

The app-of-apps layout follows [argoproj/argocd-example-apps](https://github.com/argoproj/argocd-example-apps) and the chart structure takes cues from [stefanprodan/podinfo](https://github.com/stefanprodan/podinfo). Everything here is written from scratch for the pollstack app.

## Status

These checks pass locally, and `validate.yml` runs the same ones:

- `helm lint --strict` (Helm v3.22.2) on `charts/pollstack` with the dev and prod values, and on `argocd/apps`.
- `helm template` for dev and prod piped to `kubeconform -strict` (v0.8.0): 10 resources each, all valid. With the chart-managed Secret: 11, all valid.
- `kubeconform -strict` on `argocd/root.yaml` and the rendered `argocd/apps`, with Application and AppProject checked against the schemas in the datreeio CRDs catalog: 4 resources, all valid.
- `yamllint --strict` (1.38.0) on the repository, Helm template directories excluded.
- `shellcheck` (0.12.0) and `bash -n` on both scripts.

Not yet run against a live cluster: the bootstrap script, the Argo CD sync and the promote workflow have not been executed. The prod image tag is the current pollstack commit SHA and has not been checked against the registry.
