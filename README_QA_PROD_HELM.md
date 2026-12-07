# React + NestJS + MongoDB con Helm: QA y PROD

Un solo chart Helm se reutiliza para dos releases y namespaces independientes:

- QA: release `test-qa`, namespace `test-qa`, host `test-qa.local`.
- PROD local: release `test-prod`, namespace `test-prod`, host `test-prod.local`.

## Archivos de ambiente

- `helm/test-platform/values-qa.yaml`
- `helm/test-platform/values-prod.yaml`

Los templates no se duplican. Los Services se llaman siempre `frontend`, `backend` y `mongodb` dentro de cada namespace, para mantener DNS interno estable.

## Imágenes

```bash
minikube image build -p test-lab -t test-frontend:qa /ruta/frontend
minikube image build -p test-lab -t test-backend:qa /ruta/backend
minikube image build -p test-lab -t test-frontend:prod /ruta/frontend
minikube image build -p test-lab -t test-backend:prod /ruta/backend
```

## Validar

```bash
./scripts/helm/validate-all.sh
```

## Instalar

```bash
./scripts/helm/install-all.sh
```

O por separado:

```bash
./scripts/helm/install-qa.sh
./scripts/helm/install-prod.sh
```

## Estado

```bash
./scripts/helm/status-all.sh
```

## Hosts locales

```bash
MINIKUBE_IP=$(minikube ip -p test-lab)
echo "$MINIKUBE_IP test-qa.local test-prod.local" | sudo tee -a /etc/hosts
```

## Acceso

```bash
curl http://test-qa.local/api/health
curl http://test-prod.local/api/health
```

## Eliminar

```bash
./scripts/helm/uninstall-qa.sh
./scripts/helm/uninstall-prod.sh
```

> Las contraseñas incluidas son únicamente para laboratorio local. En un entorno real usar External Secrets, Vault, AWS Secrets Manager u otro gestor externo.
