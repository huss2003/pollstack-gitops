#!/usr/bin/env bash
# Create a local kind cluster, install Argo CD and hand the cluster to Git.
# Needs: kind, kubectl, openssl. Set the repo URL in argocd/root.yaml first.
set -euo pipefail

CLUSTER_NAME="${CLUSTER_NAME:-pollstack-gitops}"
ARGOCD_VERSION="v3.6.7"
ARGOCD_MANIFEST="https://raw.githubusercontent.com/argoproj/argo-cd/${ARGOCD_VERSION}/manifests/install.yaml"
ROOT_APP="$(cd "$(dirname "$0")/.." && pwd)/argocd/root.yaml"

for tool in kind kubectl openssl; do
  command -v "$tool" >/dev/null || { echo "missing: $tool" >&2; exit 1; }
done

if grep -q 'github.com/OWNER/' "$ROOT_APP"; then
  echo "Set the repository URL in argocd/root.yaml before bootstrapping." >&2
  exit 1
fi

if grep -qx "$CLUSTER_NAME" < <(kind get clusters); then
  echo "kind cluster $CLUSTER_NAME already exists, reusing it"
else
  kind create cluster --name "$CLUSTER_NAME"
fi
CTX="kind-${CLUSTER_NAME}"
k() { kubectl --context "$CTX" "$@"; }

echo "Installing Argo CD ${ARGOCD_VERSION}"
k create namespace argocd --dry-run=client -o yaml | k apply -f -
# Server-side apply: the Argo CD CRDs are too large for client-side apply.
k apply --server-side --force-conflicts -n argocd -f "$ARGOCD_MANIFEST"
k -n argocd rollout status deployment/argocd-server --timeout=300s

# The database password stays out of Git. Each environment gets its own,
# stored only in the cluster. Pass POSTGRES_PASSWORD to choose it.
for ns in pollstack-dev pollstack-prod; do
  k create namespace "$ns" --dry-run=client -o yaml | k apply -f -
  if ! k -n "$ns" get secret pollstack-db >/dev/null 2>&1; then
    k -n "$ns" create secret generic pollstack-db \
      --from-literal=POSTGRES_PASSWORD="${POSTGRES_PASSWORD:-$(openssl rand -hex 24)}"
  fi
done

k apply -f "$ROOT_APP"

cat <<MSG

Argo CD is installed and the root application is applied.

Admin password (user: admin):
  kubectl --context $CTX -n argocd get secret argocd-initial-admin-secret \\
    -o jsonpath='{.data.password}' | base64 -d; echo

Open the UI at https://localhost:8443 (self-signed certificate):
  kubectl --context $CTX -n argocd port-forward svc/argocd-server 8443:443

Open the dev app at http://localhost:8080 (vote) and http://localhost:8081 (result):
  kubectl --context $CTX -n pollstack-dev port-forward svc/pollstack-vote 8080:80
  kubectl --context $CTX -n pollstack-dev port-forward svc/pollstack-result 8081:80

prod is not synced automatically. Sync it from the UI, or with:
  argocd app sync pollstack-prod
MSG
