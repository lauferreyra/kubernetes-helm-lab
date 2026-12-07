#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
CHART="$ROOT/helm/test-platform"
for ENV in qa prod; do
  echo "==> Validando $ENV"
  helm lint "$CHART" -f "$CHART/values-$ENV.yaml"
  helm template "test-$ENV" "$CHART" \
    --namespace "test-$ENV" \
    -f "$CHART/values-$ENV.yaml" \
    > "/tmp/test-$ENV-rendered.yaml"
  kubectl apply --dry-run=client -f "/tmp/test-$ENV-rendered.yaml" >/dev/null
  echo "OK: /tmp/test-$ENV-rendered.yaml"
done
