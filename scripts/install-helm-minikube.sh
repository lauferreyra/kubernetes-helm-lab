#!/usr/bin/env bash
set -euo pipefail

PROFILE="${PROFILE:-test-lab}"
RELEASE="${RELEASE:-test}"
NAMESPACE="${NAMESPACE:-test-qa}"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CHART="$ROOT_DIR/helm/test-platform"

command -v helm >/dev/null || { echo "Helm no está instalado" >&2; exit 1; }
command -v kubectl >/dev/null || { echo "kubectl no está instalado" >&2; exit 1; }

minikube profile "$PROFILE" >/dev/null

helm upgrade --install "$RELEASE" "$CHART" \
  --namespace "$NAMESPACE" \
  --create-namespace \
  -f "$CHART/values-minikube.yaml" \
  --wait \
  --timeout 5m

kubectl -n "$NAMESPACE" get pods,svc,ingress,pvc,networkpolicy
