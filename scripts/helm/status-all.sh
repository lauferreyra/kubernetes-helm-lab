#!/usr/bin/env bash
set -euo pipefail
for NS in test-qa test-prod; do
  echo "===== $NS ====="
  helm list -n "$NS" || true
  kubectl get pods,svc,ingress,pvc,networkpolicy -n "$NS" || true
  echo
done
