#!/usr/bin/env bash
set -euo pipefail
helm uninstall test-qa -n test-qa || true
kubectl delete namespace test-qa --ignore-not-found
