# test-platform Helm Chart

Despliega en un mismo release:

- Frontend React servido por Nginx.
- Backend NestJS.
- MongoDB con PVC.
- Ingress solo hacia el frontend.
- NetworkPolicy con flujo `Ingress -> Frontend -> Backend -> MongoDB`.
- ServiceAccount.
- Secret local o External Secrets Operator.

## Instalar en Minikube

```bash
helm upgrade --install test ./helm/test-platform \
  --namespace test-qa \
  --create-namespace \
  -f ./helm/test-platform/values-minikube.yaml
```

> El chart puede crear el Namespace, pero `--create-namespace` permite que Helm prepare el namespace donde registra el release antes de renderizar los recursos. Mantener ambos es válido para el laboratorio; también puede establecerse `namespace.create=false`.

## Renderizar antes de instalar

```bash
helm template test ./helm/test-platform \
  --namespace test-qa \
  -f ./helm/test-platform/values-minikube.yaml \
  > rendered.yaml
```

## Validar

```bash
helm lint ./helm/test-platform -f ./helm/test-platform/values-minikube.yaml
helm status test -n test-qa
helm get values test -n test-qa
helm get manifest test -n test-qa
```

## Actualizar

```bash
helm upgrade test ./helm/test-platform \
  -n test-qa \
  -f ./helm/test-platform/values-minikube.yaml \
  --set backend.image.tag=v2
```

## Rollback

```bash
helm history test -n test-qa
helm rollback test 1 -n test-qa
```

## Desinstalar

```bash
helm uninstall test -n test-qa
kubectl delete namespace test-qa
```

## External Secrets Operator

Instalar el operador:

```bash
helm repo add external-secrets https://charts.external-secrets.io
helm repo update
helm upgrade --install external-secrets external-secrets/external-secrets \
  --namespace external-secrets \
  --create-namespace
```

Luego instalar este chart agregando:

```bash
-f ./helm/test-platform/values-external-secrets.yaml
```

El provider `fake` es solo para aprendizaje local.
