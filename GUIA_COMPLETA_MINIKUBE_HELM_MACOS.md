# Guía completa: Minikube + Helm + React + NestJS + MongoDB en macOS

## 1. Objetivo

Esta guía explica cómo instalar y ejecutar en macOS el chart Helm incluido en este proyecto.

El release despliega:

- Frontend React servido por Nginx.
- Backend NestJS.
- MongoDB con almacenamiento persistente.
- Ingress únicamente hacia el frontend.
- ServiceAccount compartida por los pods.
- Secret local administrado por Helm o External Secrets Operator.
- NetworkPolicy con denegación predeterminada.

El flujo permitido es:

```text
Navegador
    |
    v
Ingress Nginx
    |
    v
Frontend React/Nginx
    |
    v
Backend NestJS
    |
    v
MongoDB
```

Las políticas permiten:

```text
Ingress Controller -> Frontend :8080
Frontend           -> Backend  :3000
Backend            -> MongoDB  :27017
Todos los pods      -> DNS      :53 TCP/UDP
```

Cualquier otra comunicación queda bloqueada.

---

## 2. Estructura del chart

```text
helm/test-platform/
├── Chart.yaml
├── values.yaml
├── values-minikube.yaml
├── values-external-secrets.yaml
├── .helmignore
├── README.md
└── templates/
    ├── _helpers.tpl
    ├── namespace.yaml
    ├── serviceaccount.yaml
    ├── secret.yaml
    ├── secretstore.yaml
    ├── externalsecret.yaml
    ├── frontend.yaml
    ├── backend.yaml
    ├── mongodb.yaml
    ├── ingress.yaml
    ├── networkpolicies.yaml
    ├── minikube-placeholders.yaml
    ├── openshift.yaml
    └── NOTES.txt
```

El release utilizado en esta guía se llama `test` y el namespace es `test-qa`.

Con esos valores, Helm genera los siguientes nombres principales:

```text
test-test-platform-frontend
test-test-platform-backend
test-test-platform-mongodb
test-test-platform-mongodb-data
test-test-platform-secrets
test-test-platform-sa
```

---

## 3. Requisitos previos

Se necesitan:

- macOS Intel o Apple Silicon.
- Homebrew.
- Docker Desktop.
- kubectl.
- Minikube.
- Helm.

### 3.1 Verificar Homebrew

```bash
brew --version
```

Cuando no esté instalado:

```bash
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
```

### 3.2 Instalar herramientas

```bash
brew update
brew install kubectl minikube helm
```

Verificar:

```bash
kubectl version --client
minikube version
helm version
```

### 3.3 Verificar Docker Desktop

Abrir Docker Desktop y esperar a que el motor quede disponible.

```bash
docker version
docker info
```

---

## 4. Crear Minikube con Calico

Las `NetworkPolicy` solo funcionan cuando el CNI del cluster las implementa. Este laboratorio utiliza Calico.

Eliminar un perfil anterior, si se desea comenzar desde cero:

```bash
minikube delete -p test-lab
```

Crear el cluster:

```bash
minikube start \
  --profile=test-lab \
  --driver=docker \
  --cni=calico \
  --cpus=4 \
  --memory=6144 \
  --disk-size=20g
```

Seleccionar el perfil como predeterminado:

```bash
minikube profile test-lab
```

Verificar:

```bash
minikube status -p test-lab
kubectl cluster-info
kubectl get nodes -o wide
kubectl get pods -A
```

El nodo debe estar en estado `Ready`.

### 4.1 Verificar Calico

```bash
kubectl get pods -n kube-system | grep -i calico
```

También:

```bash
kubectl get daemonsets -n kube-system
```

---

## 5. Activar Ingress Nginx

```bash
minikube addons enable ingress -p test-lab
```

Esperar el controlador:

```bash
kubectl -n ingress-nginx rollout status \
  deployment/ingress-nginx-controller \
  --timeout=180s
```

Verificar:

```bash
kubectl -n ingress-nginx get pods -o wide
kubectl -n ingress-nginx get services
kubectl get ingressclass
```

Debe existir una clase llamada `nginx`.

---

## 6. Preparar las aplicaciones

## 6.1 Frontend React

El navegador no puede resolver el nombre DNS interno de Kubernetes del backend. Por eso React debe usar una ruta relativa:

```typescript
const response = await fetch('/api/health');
```

Nginx, dentro del pod frontend, reenvía `/api/` hacia el Service del backend.

El archivo `frontend/nginx.conf` del proyecto debe estar incorporado en la imagen del frontend.

Ejemplo de Dockerfile para Vite:

```dockerfile
FROM node:22-alpine AS build
WORKDIR /app
COPY package*.json ./
RUN npm ci
COPY . .
RUN npm run build

FROM nginx:1.27-alpine
COPY nginx.conf /etc/nginx/conf.d/default.conf
COPY --from=build /app/dist /usr/share/nginx/html
EXPOSE 8080
CMD ["nginx", "-g", "daemon off;"]
```

## 6.2 Backend NestJS

NestJS debe escuchar en todas las interfaces:

```typescript
await app.listen(process.env.PORT ?? 3000, '0.0.0.0');
```

Debe exponer un endpoint de salud:

```text
GET /health
```

Ejemplo:

```typescript
@Get('health')
health() {
  return {
    status: 'ok',
    timestamp: new Date().toISOString(),
  };
}
```

El chart construye automáticamente `MONGO_URI` usando el Service de MongoDB y los datos del Secret.

---

## 7. Construir imágenes para Minikube

El archivo `values-minikube.yaml` utiliza:

```yaml
frontend:
  image:
    repository: test-frontend
    tag: local
    pullPolicy: Never

backend:
  image:
    repository: test-backend
    tag: local
    pullPolicy: Never
```

Por eso las imágenes deben existir dentro del perfil `test-lab`.

### 7.1 Construir frontend

```bash
minikube image build \
  -p test-lab \
  -t test-frontend:local \
  /ruta/a/tu/frontend
```

### 7.2 Construir backend

```bash
minikube image build \
  -p test-lab \
  -t test-backend:local \
  /ruta/a/tu/backend
```

### 7.3 Verificar imágenes

```bash
minikube image ls -p test-lab | grep -E 'test-frontend|test-backend'
```

### 7.4 Alternativa: cargar imágenes construidas con Docker

```bash
docker build -t test-frontend:local /ruta/a/tu/frontend
docker build -t test-backend:local /ruta/a/tu/backend

minikube image load -p test-lab test-frontend:local
minikube image load -p test-lab test-backend:local
```

---

## 8. Revisar los valores de Helm

Entrar al proyecto:

```bash
cd minikube-react-nest-mongodb
```

Ver valores predeterminados:

```bash
helm show values ./helm/test-platform
```

Ver archivo específico de Minikube:

```bash
cat ./helm/test-platform/values-minikube.yaml
```

Los valores más importantes son:

```yaml
namespace:
  name: test-qa

secrets:
  mode: local

networkPolicy:
  enabled: true
  defaultDeny: true
  allowDns: true

openshift:
  enabled: false
```

---

## 9. Validar el chart antes de instalar

### 9.1 Lint

```bash
helm lint ./helm/test-platform \
  -f ./helm/test-platform/values-minikube.yaml
```

Resultado esperado:

```text
1 chart(s) linted, 0 chart(s) failed
```

### 9.2 Renderizar sin instalar

```bash
helm template test ./helm/test-platform \
  --namespace test-qa \
  -f ./helm/test-platform/values-minikube.yaml
```

Guardar el resultado:

```bash
helm template test ./helm/test-platform \
  --namespace test-qa \
  -f ./helm/test-platform/values-minikube.yaml \
  > rendered-minikube.yaml
```

Buscar recursos generados:

```bash
grep '^kind:' rendered-minikube.yaml
```

### 9.3 Validar contra la API del cluster sin persistir

```bash
helm upgrade --install test ./helm/test-platform \
  --namespace test-qa \
  --create-namespace \
  -f ./helm/test-platform/values-minikube.yaml \
  --dry-run=server \
  --debug
```

`--dry-run=server` consulta al API Server, pero no crea los recursos.

---

## 10. Instalar el release

La instalación recomendada usa `--atomic`: si algo falla o no queda Ready antes del timeout, Helm revierte automáticamente la operación.

```bash
helm upgrade --install test ./helm/test-platform \
  --namespace test-qa \
  --create-namespace \
  -f ./helm/test-platform/values-minikube.yaml \
  --wait \
  --atomic \
  --timeout 5m
```

También se puede usar el script incluido:

```bash
chmod +x scripts/install-helm-minikube.sh
./scripts/install-helm-minikube.sh
```

### 10.1 Ver releases

```bash
helm list -n test-qa
helm list -A
```

### 10.2 Ver estado

```bash
helm status test -n test-qa
```

### 10.3 Ver notas generadas por el chart

```bash
helm get notes test -n test-qa
```

---

## 11. Verificar los recursos desplegados

```bash
kubectl -n test-qa get all
```

Vista detallada:

```bash
kubectl -n test-qa get pods -o wide
kubectl -n test-qa get deployments
kubectl -n test-qa get services
kubectl -n test-qa get ingress
kubectl -n test-qa get pvc
kubectl -n test-qa get networkpolicy
kubectl -n test-qa get serviceaccount
kubectl -n test-qa get secrets
```

Ver recursos administrados por el release:

```bash
kubectl -n test-qa get all \
  -l app.kubernetes.io/instance=test
```

Esperar individualmente:

```bash
kubectl -n test-qa rollout status \
  deployment/test-test-platform-mongodb \
  --timeout=240s

kubectl -n test-qa rollout status \
  deployment/test-test-platform-backend \
  --timeout=240s

kubectl -n test-qa rollout status \
  deployment/test-test-platform-frontend \
  --timeout=240s
```

### 11.1 Ver eventos

```bash
kubectl -n test-qa get events \
  --sort-by=.metadata.creationTimestamp
```

### 11.2 Ver manifiestos instalados por Helm

```bash
helm get manifest test -n test-qa
```

Guardar:

```bash
helm get manifest test -n test-qa > installed-manifest.yaml
```

### 11.3 Ver valores efectivos

Valores proporcionados por el usuario:

```bash
helm get values test -n test-qa
```

Todos los valores, incluidos defaults:

```bash
helm get values test -n test-qa --all
```

---

## 12. Configurar el acceso local

Obtener IP:

```bash
MINIKUBE_IP=$(minikube ip -p test-lab)
echo "$MINIKUBE_IP"
```

Agregar `test.local` a `/etc/hosts`:

```bash
grep -qE '[[:space:]]test\.local([[:space:]]|$)' /etc/hosts || \
  echo "$MINIKUBE_IP test.local" | sudo tee -a /etc/hosts
```

Verificar resolución en macOS:

```bash
dscacheutil -q host -a name test.local
```

Probar frontend:

```bash
curl -i http://test.local/
```

Probar backend pasando por el proxy del frontend:

```bash
curl -i http://test.local/api/health
```

Abrir navegador:

```bash
open http://test.local
```

### 12.1 Probar Ingress enviando manualmente Host

```bash
curl -v \
  -H 'Host: test.local' \
  "http://${MINIKUBE_IP}/"
```

### 12.2 Alternativa con port-forward

Cuando la IP de Minikube no sea accesible desde macOS:

```bash
kubectl -n test-qa port-forward \
  service/test-test-platform-frontend \
  8080:80
```

En otra terminal:

```bash
curl -i http://localhost:8080/
curl -i http://localhost:8080/api/health
open http://localhost:8080
```

---

## 13. Verificar Services, selectors y EndpointSlices

```bash
kubectl -n test-qa get services -o wide
kubectl -n test-qa get pods --show-labels
kubectl -n test-qa get endpointslices
```

Frontend:

```bash
kubectl -n test-qa get endpointslice \
  -l kubernetes.io/service-name=test-test-platform-frontend \
  -o yaml
```

Backend:

```bash
kubectl -n test-qa get endpointslice \
  -l kubernetes.io/service-name=test-test-platform-backend \
  -o yaml
```

MongoDB:

```bash
kubectl -n test-qa get endpointslice \
  -l kubernetes.io/service-name=test-test-platform-mongodb \
  -o yaml
```

Un Service sin EndpointSlice utilizable normalmente indica que sus selectors no coinciden con las etiquetas de los pods o que los pods no están Ready.

---

## 14. Inspeccionar las NetworkPolicy

```bash
kubectl -n test-qa get networkpolicy
```

Describir todas:

```bash
kubectl -n test-qa describe networkpolicy
```

El chart crea, entre otras:

```text
test-test-platform-default-deny-all
test-test-platform-allow-dns
test-test-platform-ingress-to-frontend
test-test-platform-frontend-egress-backend
test-test-platform-frontend-to-backend
test-test-platform-backend-egress-mongodb
test-test-platform-backend-to-mongodb
```

Las reglas dependen de dos etiquetas:

```text
app: frontend|backend|mongodb
app.kubernetes.io/instance: test
```

Por eso los pods de diagnóstico autorizados deben incluir ambas.

---

## 15. Crear pods de diagnóstico

Se utiliza `nicolaka/netshoot`, que incluye `curl`, `dig`, `nslookup`, `nc`, `ip` y otras herramientas.

### 15.1 Pod con identidad de frontend

```bash
kubectl -n test-qa run frontend-debug \
  --image=nicolaka/netshoot:latest \
  --labels='app=frontend,app.kubernetes.io/instance=test' \
  --restart=Never \
  --command -- sleep 3600
```

### 15.2 Pod con identidad de backend

```bash
kubectl -n test-qa run backend-debug \
  --image=nicolaka/netshoot:latest \
  --labels='app=backend,app.kubernetes.io/instance=test' \
  --restart=Never \
  --command -- sleep 3600
```

### 15.3 Pod no autorizado

```bash
kubectl -n test-qa run attacker \
  --image=nicolaka/netshoot:latest \
  --restart=Never \
  --command -- sleep 3600
```

Esperar:

```bash
kubectl -n test-qa wait \
  --for=condition=Ready \
  pod/frontend-debug pod/backend-debug pod/attacker \
  --timeout=180s
```

Ver etiquetas:

```bash
kubectl -n test-qa get pods --show-labels
```

---

## 16. Pruebas DNS

### 16.1 Resolver backend desde frontend

```bash
kubectl -n test-qa exec frontend-debug -- \
  nslookup test-test-platform-backend
```

FQDN completo:

```bash
kubectl -n test-qa exec frontend-debug -- \
  nslookup test-test-platform-backend.test-qa.svc.cluster.local
```

### 16.2 Resolver MongoDB desde backend

```bash
kubectl -n test-qa exec backend-debug -- \
  nslookup test-test-platform-mongodb
```

### 16.3 Ver configuración DNS del pod

```bash
kubectl -n test-qa exec frontend-debug -- \
  cat /etc/resolv.conf
```

### 16.4 Ver CoreDNS

```bash
kubectl -n kube-system get pods -l k8s-app=kube-dns
kubectl -n kube-system logs -l k8s-app=kube-dns --tail=100
```

La resolución DNS debería funcionar incluso en el pod atacante, porque `allow-dns` aplica a todos los pods. Resolver un nombre no implica que la conexión al puerto esté permitida.

---

## 17. Pruebas positivas de conectividad

## 17.1 Ingress -> Frontend

```bash
curl -sv --max-time 10 http://test.local/
```

Resultado esperado: respuesta HTTP del frontend, normalmente `200`.

## 17.2 Navegador -> Frontend -> Backend

```bash
curl -sv --max-time 10 http://test.local/api/health
```

Resultado esperado: respuesta del endpoint `/health` de NestJS.

## 17.3 Frontend -> Backend por Service

```bash
kubectl -n test-qa exec frontend-debug -- \
  curl -sv \
  --connect-timeout 3 \
  --max-time 10 \
  http://test-test-platform-backend:3000/health
```

Por FQDN:

```bash
kubectl -n test-qa exec frontend-debug -- \
  curl -sv \
  --connect-timeout 3 \
  --max-time 10 \
  http://test-test-platform-backend.test-qa.svc.cluster.local:3000/health
```

Resultado esperado: `HTTP 200`.

## 17.4 Backend -> MongoDB por TCP

```bash
kubectl -n test-qa exec backend-debug -- \
  nc -vz -w 3 test-test-platform-mongodb 27017
```

Resultado esperado: puerto abierto.

## 17.5 Comprobar MongoDB con autenticación

Obtener credenciales del Secret local:

```bash
MONGO_USER=$(kubectl -n test-qa get secret \
  test-test-platform-secrets \
  -o jsonpath='{.data.MONGO_ROOT_USERNAME}' | base64 --decode)

MONGO_PASS=$(kubectl -n test-qa get secret \
  test-test-platform-secrets \
  -o jsonpath='{.data.MONGO_ROOT_PASSWORD}' | base64 --decode)

MONGO_DB=$(kubectl -n test-qa get secret \
  test-test-platform-secrets \
  -o jsonpath='{.data.MONGO_DATABASE}' | base64 --decode)
```

Ejecutar ping desde el pod de MongoDB:

```bash
kubectl -n test-qa exec \
  deployment/test-test-platform-mongodb -- \
  mongosh \
  --quiet \
  --username "$MONGO_USER" \
  --password "$MONGO_PASS" \
  --authenticationDatabase admin \
  --eval 'db.adminCommand({ ping: 1 })'
```

Resultado esperado:

```javascript
{ ok: 1 }
```

## 17.6 Verificar que el backend recibió MONGO_URI

No se recomienda imprimir la URI completa porque contiene la contraseña. Ver únicamente que exista:

```bash
kubectl -n test-qa exec \
  deployment/test-test-platform-backend -- \
  sh -c 'test -n "$MONGO_URI" && echo "MONGO_URI configurada"'
```

---

## 18. Pruebas negativas: tráfico que debe quedar bloqueado

En estas pruebas, un timeout es el resultado correcto. Se usan tiempos cortos para no dejar el comando esperando demasiado.

## 18.1 Atacante -> Backend

```bash
kubectl -n test-qa exec attacker -- \
  curl -sv \
  --connect-timeout 3 \
  --max-time 5 \
  http://test-test-platform-backend:3000/health
```

Debe fallar por timeout.

## 18.2 Atacante -> MongoDB

```bash
kubectl -n test-qa exec attacker -- \
  nc -vz -w 3 test-test-platform-mongodb 27017
```

Debe fallar.

## 18.3 Atacante -> Frontend interno

```bash
kubectl -n test-qa exec attacker -- \
  curl -sv \
  --connect-timeout 3 \
  --max-time 5 \
  http://test-test-platform-frontend:80/
```

Debe fallar porque el frontend solo acepta ingreso desde el controlador Ingress.

## 18.4 Frontend -> MongoDB

```bash
kubectl -n test-qa exec frontend-debug -- \
  nc -vz -w 3 test-test-platform-mongodb 27017
```

Debe fallar: el frontend solo tiene permitido salir hacia el backend y DNS.

## 18.5 Backend -> Frontend

```bash
kubectl -n test-qa exec backend-debug -- \
  curl -sv \
  --connect-timeout 3 \
  --max-time 5 \
  http://test-test-platform-frontend:80/
```

Debe fallar: el backend solo puede salir hacia MongoDB y DNS.

## 18.6 Frontend -> Internet

```bash
kubectl -n test-qa exec frontend-debug -- \
  curl -I \
  --connect-timeout 3 \
  --max-time 5 \
  https://example.com
```

Debe fallar porque `networkPolicy.externalEgress.frontend` está vacío.

## 18.7 Backend -> Internet

```bash
kubectl -n test-qa exec backend-debug -- \
  curl -I \
  --connect-timeout 3 \
  --max-time 5 \
  https://example.com
```

Debe fallar porque `networkPolicy.externalEgress.backend` está vacío.

---

## 19. Probar conectividad por ClusterIP

Obtener IP del backend:

```bash
BACKEND_IP=$(kubectl -n test-qa get service \
  test-test-platform-backend \
  -o jsonpath='{.spec.clusterIP}')

echo "$BACKEND_IP"
```

Probar desde frontend:

```bash
kubectl -n test-qa exec frontend-debug -- \
  curl -sv \
  --connect-timeout 3 \
  --max-time 10 \
  "http://${BACKEND_IP}:3000/health"
```

Obtener IP de MongoDB:

```bash
MONGO_IP=$(kubectl -n test-qa get service \
  test-test-platform-mongodb \
  -o jsonpath='{.spec.clusterIP}')
```

Probar desde backend:

```bash
kubectl -n test-qa exec backend-debug -- \
  nc -vz -w 3 "$MONGO_IP" 27017
```

Interpretación:

- Funciona por IP y falla por nombre: revisar DNS.
- Falla por IP y nombre: revisar Service, endpoints, puertos, pods y NetworkPolicy.

---

## 20. Logs y diagnóstico

Frontend:

```bash
kubectl -n test-qa logs \
  deployment/test-test-platform-frontend \
  --tail=200
```

Backend:

```bash
kubectl -n test-qa logs \
  deployment/test-test-platform-backend \
  --tail=200
```

MongoDB:

```bash
kubectl -n test-qa logs \
  deployment/test-test-platform-mongodb \
  --tail=200
```

Seguir logs:

```bash
kubectl -n test-qa logs -f \
  deployment/test-test-platform-backend
```

Logs del contenedor anterior:

```bash
kubectl -n test-qa logs \
  deployment/test-test-platform-backend \
  --previous
```

Describir recursos:

```bash
kubectl -n test-qa describe \
  deployment/test-test-platform-frontend

kubectl -n test-qa describe \
  deployment/test-test-platform-backend

kubectl -n test-qa describe \
  deployment/test-test-platform-mongodb
```

Ingress:

```bash
kubectl -n test-qa describe ingress test-test-platform
```

Logs del controlador:

```bash
kubectl -n ingress-nginx logs \
  deployment/ingress-nginx-controller \
  --tail=200
```

---

## 21. Verificar persistencia de MongoDB

Insertar un documento:

```bash
kubectl -n test-qa exec \
  deployment/test-test-platform-mongodb -- \
  mongosh \
  --quiet \
  --username "$MONGO_USER" \
  --password "$MONGO_PASS" \
  --authenticationDatabase admin \
  "$MONGO_DB" \
  --eval 'db.pruebas.insertOne({mensaje:"persistencia-ok", fecha:new Date()})'
```

Reiniciar MongoDB mediante Helm, cambiando una anotación del pod:

```bash
helm upgrade test ./helm/test-platform \
  --namespace test-qa \
  -f ./helm/test-platform/values-minikube.yaml \
  --set-string mongodb.podAnnotations.restartedAt="$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
  --wait \
  --timeout 5m
```

Consultar después del reinicio:

```bash
kubectl -n test-qa exec \
  deployment/test-test-platform-mongodb -- \
  mongosh \
  --quiet \
  --username "$MONGO_USER" \
  --password "$MONGO_PASS" \
  --authenticationDatabase admin \
  "$MONGO_DB" \
  --eval 'db.pruebas.find().toArray()'
```

El documento debe continuar existiendo porque el Deployment monta el PVC `test-test-platform-mongodb-data`.

---

## 22. Actualizar imágenes con Helm

Construir una nueva versión del backend:

```bash
minikube image build \
  -p test-lab \
  -t test-backend:v2 \
  /ruta/a/tu/backend
```

Actualizar el release:

```bash
helm upgrade test ./helm/test-platform \
  --namespace test-qa \
  -f ./helm/test-platform/values-minikube.yaml \
  --set backend.image.tag=v2 \
  --wait \
  --atomic \
  --timeout 5m
```

Ver imagen aplicada:

```bash
kubectl -n test-qa get deployment \
  test-test-platform-backend \
  -o jsonpath='{.spec.template.spec.containers[0].image}{"\n"}'
```

Ver revisiones:

```bash
helm history test -n test-qa
```

**Importante:** un valor pasado con `--set` no se conserva automáticamente en un upgrade futuro si se vuelve a ejecutar únicamente con el archivo original. Para conservarlo, actualizar `values-minikube.yaml` o utilizar `--reuse-values` conscientemente.

---

## 23. Escalar frontend y backend con Helm

```bash
helm upgrade test ./helm/test-platform \
  --namespace test-qa \
  -f ./helm/test-platform/values-minikube.yaml \
  --set frontend.replicaCount=2 \
  --set backend.replicaCount=2 \
  --wait \
  --timeout 5m
```

Verificar:

```bash
kubectl -n test-qa get pods -o wide
kubectl -n test-qa get endpointslices
```

Restaurar:

```bash
helm upgrade test ./helm/test-platform \
  --namespace test-qa \
  -f ./helm/test-platform/values-minikube.yaml \
  --set frontend.replicaCount=1 \
  --set backend.replicaCount=1 \
  --wait
```

No se debe escalar este MongoDB simple a varias réplicas. Para alta disponibilidad se requiere replica set u operador.

---

## 24. Rollback con Helm

Ver historial:

```bash
helm history test -n test-qa
```

Ver una revisión concreta:

```bash
helm get manifest test -n test-qa --revision 1
helm get values test -n test-qa --revision 1
```

Volver a una revisión:

```bash
helm rollback test 1 \
  --namespace test-qa \
  --wait \
  --timeout 5m
```

Verificar:

```bash
helm status test -n test-qa
helm history test -n test-qa
kubectl -n test-qa get pods
```

---

## 25. Usar un Secret local sin exponer la contraseña en el comando

Crear un archivo local no versionado:

```bash
cat > values-secrets.local.yaml <<'YAML'
secrets:
  mode: local
  local:
    rootUsername: testadmin
    rootPassword: una-password-local-segura
    database: testdb
YAML
```

Agregar a `.gitignore`:

```bash
echo 'values-secrets.local.yaml' >> .gitignore
```

Instalar o actualizar:

```bash
helm upgrade --install test ./helm/test-platform \
  --namespace test-qa \
  --create-namespace \
  -f ./helm/test-platform/values-minikube.yaml \
  -f ./values-secrets.local.yaml \
  --wait \
  --atomic \
  --timeout 5m
```

Los últimos archivos `-f` tienen prioridad sobre los anteriores.

---

## 26. Usar External Secrets Operator con Helm

El chart puede cambiar de `secrets.mode=local` a `secrets.mode=external`.

### 26.1 Instalar el operador

```bash
helm repo add external-secrets \
  https://charts.external-secrets.io

helm repo update
```

```bash
helm upgrade --install external-secrets \
  external-secrets/external-secrets \
  --namespace external-secrets \
  --create-namespace \
  --wait \
  --timeout 5m
```

Verificar:

```bash
helm list -n external-secrets
kubectl -n external-secrets get pods
kubectl get crd | grep external-secrets
```

### 26.2 Cambiar el release de la aplicación

```bash
helm upgrade test ./helm/test-platform \
  --namespace test-qa \
  -f ./helm/test-platform/values-minikube.yaml \
  -f ./helm/test-platform/values-external-secrets.yaml \
  --wait \
  --atomic \
  --timeout 5m
```

El ejemplo usa el provider `fake` solo para laboratorio.

### 26.3 Verificar recursos

```bash
kubectl -n test-qa get secretstore
kubectl -n test-qa get externalsecret
kubectl -n test-qa describe externalsecret
kubectl -n test-qa get secret test-test-platform-secrets
```

Esperar sincronización:

```bash
kubectl -n test-qa wait \
  --for=condition=Ready \
  externalsecret/test-test-platform \
  --timeout=120s
```

Cuando el nombre exacto difiera, obtenerlo con:

```bash
kubectl -n test-qa get externalsecret
```

Volver al Secret local:

```bash
helm upgrade test ./helm/test-platform \
  --namespace test-qa \
  -f ./helm/test-platform/values-minikube.yaml \
  --set secrets.mode=local \
  --wait \
  --timeout 5m
```

---

## 27. Ver diferencias antes de un upgrade

Helm estándar no trae un comando `diff`. Se puede instalar el plugin:

```bash
helm plugin install \
  https://github.com/databus23/helm-diff
```

Verificar:

```bash
helm plugin list
```

Comparar:

```bash
helm diff upgrade test ./helm/test-platform \
  --namespace test-qa \
  -f ./helm/test-platform/values-minikube.yaml \
  --set backend.image.tag=v2
```

Este paso es opcional, pero muy útil para revisar cambios antes de aplicarlos.

---

## 28. Empaquetar el chart

Actualizar dependencias, aunque actualmente no tenga subcharts:

```bash
helm dependency update ./helm/test-platform
```

Empaquetar:

```bash
mkdir -p dist
helm package ./helm/test-platform --destination ./dist
```

Ver paquete:

```bash
ls -lh dist/
```

Instalar desde el paquete `.tgz`:

```bash
helm upgrade --install test ./dist/test-platform-0.1.0.tgz \
  --namespace test-qa \
  --create-namespace \
  -f ./helm/test-platform/values-minikube.yaml \
  --wait
```

---

## 29. Métricas y dashboard

Activar metrics-server:

```bash
minikube addons enable metrics-server -p test-lab
```

Esperar:

```bash
kubectl -n kube-system rollout status \
  deployment/metrics-server \
  --timeout=180s
```

Ver consumo:

```bash
kubectl top nodes
kubectl -n test-qa top pods
```

Abrir dashboard:

```bash
minikube dashboard -p test-lab
```

---

## 30. Diagnóstico de errores comunes

## 30.1 `ErrImageNeverPull`

```bash
minikube image ls -p test-lab | grep -E 'test-frontend|test-backend'
```

La imagen no existe dentro del perfil o el tag no coincide con los valores Helm.

Ver imagen solicitada:

```bash
kubectl -n test-qa get pod \
  -l app=backend \
  -o jsonpath='{.items[0].spec.containers[0].image}{"\n"}'
```

## 30.2 `CrashLoopBackOff`

```bash
kubectl -n test-qa logs \
  deployment/test-test-platform-backend \
  --previous
```

## 30.3 Backend no queda Ready

```bash
kubectl -n test-qa describe deployment/test-test-platform-backend
kubectl -n test-qa logs deployment/test-test-platform-backend
```

Confirmar que:

```text
NestJS escucha en 0.0.0.0:3000
GET /health devuelve una respuesta exitosa
```

## 30.4 Ingress devuelve 404

```bash
kubectl -n test-qa describe ingress test-test-platform
kubectl -n ingress-nginx logs \
  deployment/ingress-nginx-controller \
  --tail=200
```

Probar Host manual:

```bash
curl -v -H 'Host: test.local' \
  "http://$(minikube ip -p test-lab)/"
```

## 30.5 Service sin endpoints

```bash
kubectl -n test-qa get pods --show-labels
kubectl -n test-qa get svc test-test-platform-backend -o yaml
kubectl -n test-qa get endpointslice \
  -l kubernetes.io/service-name=test-test-platform-backend
```

## 30.6 PVC en Pending

```bash
kubectl get storageclass
kubectl -n test-qa describe pvc \
  test-test-platform-mongodb-data
```

## 30.7 NetworkPolicy no bloquea

```bash
kubectl -n test-qa get networkpolicy
kubectl get pods -n kube-system | grep -i calico
```

Confirmar que los pods de prueba tengan las etiquetas correctas.

## 30.8 Error de Helm durante instalación

```bash
helm status test -n test-qa
helm history test -n test-qa
kubectl -n test-qa get events \
  --sort-by=.metadata.creationTimestamp
```

Renderizar con debug:

```bash
helm template test ./helm/test-platform \
  --namespace test-qa \
  -f ./helm/test-platform/values-minikube.yaml \
  --debug
```

## 30.9 Release name already exists

Ver releases:

```bash
helm list -A --all
```

Reutilizar con `helm upgrade --install`, o eliminar:

```bash
helm uninstall test -n test-qa
```

---

## 31. Limpiar pods de diagnóstico

```bash
kubectl -n test-qa delete pod \
  frontend-debug backend-debug attacker \
  --ignore-not-found
```

---

## 32. Desinstalar con Helm

```bash
helm uninstall test -n test-qa
```

Verificar:

```bash
helm list -n test-qa --all
kubectl -n test-qa get all
```

El namespace y ciertos recursos pueden permanecer. Para eliminar todo el laboratorio de aplicación:

```bash
kubectl delete namespace test-qa
```

Eliminar External Secrets Operator, cuando se instaló:

```bash
helm uninstall external-secrets -n external-secrets
kubectl delete namespace external-secrets
```

Detener Minikube conservando el cluster:

```bash
minikube stop -p test-lab
```

Eliminar el cluster:

```bash
minikube delete -p test-lab
```

---

## 33. Secuencia resumida de ejecución

```bash
# 1. Crear cluster
minikube start \
  --profile=test-lab \
  --driver=docker \
  --cni=calico \
  --cpus=4 \
  --memory=6144

# 2. Activar Ingress
minikube addons enable ingress -p test-lab

# 3. Construir imágenes
minikube image build -p test-lab \
  -t test-frontend:local /ruta/frontend

minikube image build -p test-lab \
  -t test-backend:local /ruta/backend

# 4. Validar chart
helm lint ./helm/test-platform \
  -f ./helm/test-platform/values-minikube.yaml

# 5. Instalar
helm upgrade --install test ./helm/test-platform \
  --namespace test-qa \
  --create-namespace \
  -f ./helm/test-platform/values-minikube.yaml \
  --wait \
  --atomic \
  --timeout 5m

# 6. Configurar dominio
MINIKUBE_IP=$(minikube ip -p test-lab)
echo "$MINIKUBE_IP test.local" | sudo tee -a /etc/hosts

# 7. Probar
curl -i http://test.local/
curl -i http://test.local/api/health

# 8. Ver release
helm status test -n test-qa
helm history test -n test-qa
```

---

## 34. Matriz final de pruebas esperadas

| Prueba | Resultado esperado |
|---|---|
| macOS -> Ingress -> Frontend | Permitida |
| macOS -> `/api/health` -> Frontend -> Backend | Permitida |
| Frontend autorizado -> Backend | Permitida |
| Backend autorizado -> MongoDB | Permitida |
| Todos los pods -> DNS | Permitida |
| Atacante -> Frontend | Bloqueada |
| Atacante -> Backend | Bloqueada |
| Atacante -> MongoDB | Bloqueada |
| Frontend -> MongoDB | Bloqueada |
| Backend -> Frontend | Bloqueada |
| Frontend -> Internet | Bloqueada |
| Backend -> Internet | Bloqueada |

Esta matriz valida que el chart cumple el flujo de mínima conectividad:

```text
Ingress -> Frontend -> Backend -> MongoDB
```
