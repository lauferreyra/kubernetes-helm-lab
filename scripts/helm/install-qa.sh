#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
helm upgrade --install test-qa "$ROOT/helm/test-platform" \
  --namespace test-qa --create-namespace \
  -f "$ROOT/helm/test-platform/values-qa.yaml" \
  --wait --atomic --timeout 10m
