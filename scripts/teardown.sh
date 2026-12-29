#!/usr/bin/env bash
# Delete the kind cluster created by bootstrap.sh, with everything in it.
set -euo pipefail

CLUSTER_NAME="${CLUSTER_NAME:-pollstack-gitops}"
kind delete cluster --name "$CLUSTER_NAME"
