# React + NestJS + MongoDB en Minikube

## Arquitectura

```text
Navegador
   |
Ingress Controller
   |
Frontend (Nginx + React)
   | /api proxy interno
Backend NestJS
   |
MongoDB
```

El Ingress publica solamente el Service `frontend`. Para que el navegador no
acceda directamente al backend, Nginx dentro del pod frontend reenvía `/api/*`
a `http://backend:3000`. El código React debe usar rutas relativas, por ejemplo:

```ts
fetch('/api/users')
```

## 1. Requisitos macOS

```bash
brew install minikube kubectl helm
```

Docker Desktop debe estar iniciado.

## 2. Crear Minikube con NetworkPolicy real

```bash
minikube start --driver=docker --cni=calico --cpus=4 --memory=6144
minikube addons enable ingress
```

> Los objetos NetworkPolicy solamente son efectivos cuando el CNI del cluster
> los implementa. Por eso este laboratorio usa Calico.

## 3. Instalar External Secrets Operator

```bash
helm repo add external-secrets https://charts.external-secrets.io
helm repo update
helm install external-secrets external-secrets/external-secrets \
  --namespace external-secrets \
  --create-namespace
kubectl -n external-secrets rollout status deployment/external-secrets
```

El `SecretStore` incluido usa el provider `fake`, válido sólo para aprendizaje.

## 4. Preparar las imágenes locales

Desde la raíz de cada proyecto:

```bash
minikube image build -t test-frontend:local ./frontend
minikube image build -t test-backend:local ./backend
```

El frontend debe escuchar en `8080` y usar el `frontend/nginx.conf` de este
paquete. Un Dockerfile típico termina con:

```dockerfile
COPY nginx.conf /etc/nginx/conf.d/default.conf
EXPOSE 8080
CMD ["nginx", "-g", "daemon off;"]
```

MongoDB usa `mongo:8`. Para usar tu Dockerfile propio, construir
`test-mongodb:local`, reemplazar la imagen y agregar `imagePullPolicy: Never`.

## 5. Desplegar

```bash
./scripts/apply-minikube.sh
```

Agregar resolución local:

```bash
echo "$(minikube ip) test.local" | sudo tee -a /etc/hosts
```

Abrir:

```bash
open http://test.local
```

## 6. Verificaciones

```bash
kubectl -n test-qa get all
kubectl -n test-qa get ingress,networkpolicy,pvc
kubectl -n test-qa logs deployment/frontend
kubectl -n test-qa logs deployment/backend
kubectl -n test-qa logs deployment/mongodb
```

Probar Front -> Backend:

```bash
kubectl -n test-qa exec deployment/frontend -- \
  wget -qO- http://backend:3000/health
```

Probar que un pod no autorizado no puede acceder al backend:

```bash
kubectl -n test-qa run attacker --image=curlimages/curl:latest \
  --restart=Never --command -- sleep 3600
kubectl -n test-qa exec attacker -- curl --max-time 3 http://backend:3000/health
```

La segunda llamada debe fallar. El pod `attacker` tampoco tiene egress DNS por
la política predeterminada salvo la regla DNS general; aun resolviendo el Service,
no coincide con la etiqueta `app: frontend`.

## 7. Diferencias con OpenShift/ROSA

- `Project` es un recurso OpenShift; Kubernetes estándar usa `Namespace`.
- `EgressIP` y `EgressFirewall` pertenecen a OpenShift con OVN-Kubernetes.
- Las anotaciones `alb.ingress.kubernetes.io/*` requieren AWS Load Balancer Controller;
  el Ingress local usa el controlador de Minikube.
- `ExternalSecret` y `SecretStore` requieren External Secrets Operator.
- Una anotación IAM en un ServiceAccount no produce efecto por sí sola en Minikube.

Los ejemplos de OpenShift/AWS están en `manifests/openshift-aws` y contienen
valores que deben reemplazarse antes de usarlos.
