#!/usr/bin/env bash
set -euo pipefail
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
M="$DIR/manifests/minikube"

kubectl apply -f "$M/01-test-qa-namespace.yaml"
kubectl apply -f "$M/02-test-qa-project.yaml"
kubectl apply -f "$M/10-sa-test-qa.yaml"
kubectl apply -f "$M/11-secretStore-test-qa.yaml"
kubectl apply -f "$M/09-externalSecret-test-qa.yaml"

kubectl -n test-qa wait --for=condition=Ready secretstore/test-local-secret-store --timeout=120s
kubectl -n test-qa wait --for=jsonpath='{.status.conditions[0].status}'=True externalsecret/test-application-secrets --timeout=120s

kubectl apply -f "$M/12-workloads-and-services.yaml"
kubectl apply -f "$M/05-test-deny-by-default.yaml"
kubectl apply -f "$M/03-test-allow-from-ingress.yaml"
kubectl apply -f "$M/04-test-allow-same-namespace.yaml"
kubectl apply -f "$M/06-test-qa-egress-ip.yaml"
kubectl apply -f "$M/07-test-qa-egress-firewall.yaml"
kubectl apply -f "$M/08-test-qa-ingress.yaml"

kubectl -n test-qa get pods,svc,ingress,networkpolicy
