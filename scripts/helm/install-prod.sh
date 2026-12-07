#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
helm upgrade --install test-prod "$ROOT/helm/test-platform" \
  --namespace test-prod --create-namespace \
  -f "$ROOT/helm/test-platform/values-prod.yaml" \
  --wait --atomic --timeout 10m
