#!/usr/bin/env bash
set -euo pipefail
helm uninstall test-prod -n test-prod || true
kubectl delete namespace test-prod --ignore-not-found
