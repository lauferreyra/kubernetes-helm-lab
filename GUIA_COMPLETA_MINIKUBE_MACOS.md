# Guía completa: React + NestJS + MongoDB en Minikube sobre macOS

## 1. Arquitectura

```text
Navegador macOS
      |
      | http://test.local
      v
Ingress Controller (ingress-nginx)
      |
      v
Service frontend :80
      |
      v
Pod frontend React + Nginx :8080
      |
      | http://backend:3000
      v
Service backend :3000
      |
      v
Pod backend NestJS :3000
      |
      | mongodb://mongodb:27017
      v
Service mongodb :27017
      |
      v
Pod MongoDB :27017 + PVC
```

Flujos permitidos:

- Ingress Controller -> Frontend TCP 8080.
- Frontend -> Backend TCP 3000.
- Backend -> MongoDB TCP 27017.
- Todos los pods -> CoreDNS TCP/UDP 53.

El resto queda bloqueado por `default-deny-all`.

## 2. Requisitos

- macOS Intel o Apple Silicon.
- Homebrew.
- Docker Desktop iniciado.
- Al menos 4 CPU y 6 GB de RAM disponibles para Minikube.

Verificar arquitectura:

```bash
uname -m
```

Verificar Homebrew:

```bash
brew --version
```

Instalar Homebrew cuando no exista:

```bash
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
```

Instalar herramientas:

```bash
brew update
brew install minikube kubectl helm
```

Verificar:

```bash
minikube version
kubectl version --client
helm version
```

Instalar Docker Desktop, iniciarlo y comprobar:

```bash
docker version
docker info
```

## 3. Crear el cluster

Eliminar un cluster anterior, si se desea comenzar limpio:

```bash
minikube delete
```

Crear Minikube con Docker y Calico:

```bash
minikube start \
  --driver=docker \
  --cni=calico \
  --cpus=4 \
  --memory=6144 \
  --disk-size=20g \
  --profile=test-lab
```

Usar el perfil en la terminal actual:

```bash
minikube profile test-lab
```

Verificar estado:

```bash
minikube status -p test-lab
kubectl cluster-info
kubectl get nodes -o wide
kubectl get pods -A
```

Verificar Calico:

```bash
kubectl get pods -n kube-system | grep -i calico
```

## 4. Activar Ingress

```bash
minikube addons enable ingress -p test-lab
```

Esperar al controlador:

```bash
kubectl -n ingress-nginx rollout status deployment/ingress-nginx-controller --timeout=180s
kubectl -n ingress-nginx get pods,svc
```

Consultar addons:

```bash
minikube addons list -p test-lab
```

## 5. Instalar External Secrets Operator

```bash
helm repo add external-secrets https://charts.external-secrets.io
helm repo update

helm upgrade --install external-secrets \
  external-secrets/external-secrets \
  --namespace external-secrets \
  --create-namespace
```

Esperar componentes:

```bash
kubectl -n external-secrets get deployments
kubectl -n external-secrets rollout status deployment/external-secrets --timeout=180s
kubectl -n external-secrets rollout status deployment/external-secrets-cert-controller --timeout=180s
kubectl -n external-secrets rollout status deployment/external-secrets-webhook --timeout=180s
```

Verificar CRD:

```bash
kubectl get crd | grep external-secrets
kubectl api-resources | grep -E 'ExternalSecret|SecretStore'
```

## 6. Preparar el frontend

React debe consumir rutas relativas:

```ts
fetch('/api/users')
```

No debe utilizar `http://backend:3000` desde el navegador, porque ese nombre sólo existe dentro del cluster.

Copiar el archivo incluido:

```bash
cp minikube-react-nest-mongodb/frontend/nginx.conf /ruta/a/tu/frontend/nginx.conf
```

El Dockerfile del frontend debe copiarlo y escuchar en 8080. Ejemplo:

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

Para Create React App, normalmente reemplazar `/app/dist` por `/app/build`.

## 7. Preparar el backend

NestJS debe escuchar en todas las interfaces:

```ts
await app.listen(process.env.PORT ?? 3000, '0.0.0.0');
```

Debe existir un endpoint de salud:

```text
GET /health
```

El backend recibe:

```text
MONGO_URI=mongodb://usuario:password@mongodb:27017/testdb?authSource=admin
```

## 8. Construir las imágenes dentro de Minikube

Desde el directorio padre de cada proyecto:

```bash
minikube image build -p test-lab \
  -t test-frontend:local \
  /ruta/a/tu/frontend

minikube image build -p test-lab \
  -t test-backend:local \
  /ruta/a/tu/backend
```

Verificar imágenes:

```bash
minikube image ls -p test-lab | grep -E 'test-frontend|test-backend|mongo'
```

También puede cargarse una imagen construida con Docker:

```bash
docker build -t test-frontend:local /ruta/a/tu/frontend
minikube image load -p test-lab test-frontend:local
```

## 9. Aplicar los manifiestos en orden

Ubicarse en la carpeta descargada:

```bash
cd minikube-react-nest-mongodb
```

Crear namespace y recursos base:

```bash
kubectl apply -f manifests/minikube/01-test-qa-namespace.yaml
kubectl apply -f manifests/minikube/02-test-qa-project.yaml
kubectl apply -f manifests/minikube/10-sa-test-qa.yaml
```

Crear proveedor local y secreto externo:

```bash
kubectl apply -f manifests/minikube/11-secretStore-test-qa.yaml
kubectl apply -f manifests/minikube/09-externalSecret-test-qa.yaml
```

Esperar Secret:

```bash
kubectl -n test-qa get secretstore
kubectl -n test-qa get externalsecret
kubectl -n test-qa describe externalsecret test-application-secrets
kubectl -n test-qa wait \
  --for=condition=Ready \
  externalsecret/test-application-secrets \
  --timeout=120s
kubectl -n test-qa get secret test-application-secrets
```

Aplicar políticas de red:

```bash
kubectl apply -f manifests/minikube/05-test-deny-by-default.yaml
kubectl apply -f manifests/minikube/03-test-allow-from-ingress.yaml
kubectl apply -f manifests/minikube/04-test-allow-same-namespace.yaml
```

Aplicar recursos didácticos que reemplazan objetos exclusivos de OpenShift:

```bash
kubectl apply -f manifests/minikube/06-test-qa-egress-ip.yaml
kubectl apply -f manifests/minikube/07-test-qa-egress-firewall.yaml
```

Desplegar aplicaciones:

```bash
kubectl apply -f manifests/minikube/12-workloads-and-services.yaml
```

Esperar rollouts:

```bash
kubectl -n test-qa rollout status deployment/mongodb --timeout=240s
kubectl -n test-qa rollout status deployment/backend --timeout=240s
kubectl -n test-qa rollout status deployment/frontend --timeout=240s
```

Aplicar Ingress:

```bash
kubectl apply -f manifests/minikube/08-test-qa-ingress.yaml
```

Alternativa automática:

```bash
chmod +x scripts/apply-minikube.sh
./scripts/apply-minikube.sh
```

## 10. Verificar recursos

```bash
kubectl -n test-qa get all
kubectl -n test-qa get pods -o wide
kubectl -n test-qa get deployments
kubectl -n test-qa get services
kubectl -n test-qa get ingress
kubectl -n test-qa get pvc
kubectl -n test-qa get networkpolicy
kubectl -n test-qa get serviceaccount
kubectl -n test-qa get secretstore,externalsecret
```

Ver eventos ordenados:

```bash
kubectl -n test-qa get events --sort-by=.metadata.creationTimestamp
```

Describir recursos:

```bash
kubectl -n test-qa describe pod -l app=frontend
kubectl -n test-qa describe pod -l app=backend
kubectl -n test-qa describe pod -l app=mongodb
kubectl -n test-qa describe ingress test-frontend
kubectl -n test-qa describe pvc mongodb-data
```

## 11. Acceder desde macOS

Obtener IP:

```bash
minikube ip -p test-lab
```

Agregar host evitando duplicados:

```bash
MINIKUBE_IP=$(minikube ip -p test-lab)
grep -qE '[[:space:]]test\.local([[:space:]]|$)' /etc/hosts || \
  echo "$MINIKUBE_IP test.local" | sudo tee -a /etc/hosts
```

Probar resolución:

```bash
dscacheutil -q host -a name test.local
ping -c 1 test.local
```

Probar HTTP:

```bash
curl -v http://test.local/
curl -i http://test.local/api/health
open http://test.local
```

En algunos macOS con Docker driver, `minikube ip` puede no ser accesible directamente. Usar:

```bash
minikube tunnel -p test-lab
```

Mantener esa terminal abierta. Otra alternativa para diagnóstico es port-forward:

```bash
kubectl -n test-qa port-forward service/frontend 8080:80
```

Y abrir:

```bash
open http://localhost:8080
curl -i http://localhost:8080/api/health
```

## 12. Pruebas de DNS

Crear pod autorizado de diagnóstico con etiqueta frontend:

```bash
kubectl -n test-qa run frontend-debug \
  --image=nicolaka/netshoot:latest \
  --labels=app=frontend \
  --restart=Never \
  --command -- sleep 3600

kubectl -n test-qa wait --for=condition=Ready pod/frontend-debug --timeout=120s
```

Resolver Services:

```bash
kubectl -n test-qa exec frontend-debug -- nslookup backend
kubectl -n test-qa exec frontend-debug -- nslookup backend.test-qa.svc.cluster.local
kubectl -n test-qa exec frontend-debug -- nslookup mongodb
```

Ver configuración DNS:

```bash
kubectl -n test-qa exec frontend-debug -- cat /etc/resolv.conf
kubectl -n kube-system get pods -l k8s-app=kube-dns
kubectl -n kube-system logs -l k8s-app=kube-dns --tail=100
```

## 13. Pruebas positivas de conectividad

### 13.1 Ingress -> Frontend

```bash
curl -i http://test.local/
```

### 13.2 Frontend -> Backend

Desde el contenedor real, si posee `wget`:

```bash
kubectl -n test-qa exec deployment/frontend -- \
  wget -S -O- http://backend:3000/health
```

Desde el pod de diagnóstico autorizado:

```bash
kubectl -n test-qa exec frontend-debug -- \
  curl -sv --connect-timeout 3 http://backend:3000/health
```

Prueba por FQDN:

```bash
kubectl -n test-qa exec frontend-debug -- \
  curl -sv http://backend.test-qa.svc.cluster.local:3000/health
```

### 13.3 Backend -> MongoDB

Crear pod de diagnóstico con etiqueta backend:

```bash
kubectl -n test-qa run backend-debug \
  --image=nicolaka/netshoot:latest \
  --labels=app=backend \
  --restart=Never \
  --command -- sleep 3600

kubectl -n test-qa wait --for=condition=Ready pod/backend-debug --timeout=120s
```

Probar TCP:

```bash
kubectl -n test-qa exec backend-debug -- \
  nc -vz -w 3 mongodb 27017
```

Probar con mongosh desde el pod MongoDB:

```bash
MONGO_USER=$(kubectl -n test-qa get secret test-application-secrets \
  -o jsonpath='{.data.MONGO_ROOT_USERNAME}' | base64 --decode)
MONGO_PASS=$(kubectl -n test-qa get secret test-application-secrets \
  -o jsonpath='{.data.MONGO_ROOT_PASSWORD}' | base64 --decode)

kubectl -n test-qa exec deployment/mongodb -- \
  mongosh --quiet \
  --username "$MONGO_USER" \
  --password "$MONGO_PASS" \
  --authenticationDatabase admin \
  --eval 'db.adminCommand({ ping: 1 })'
```

Verificar la conexión del backend mediante logs:

```bash
kubectl -n test-qa logs deployment/backend --tail=200
```

## 14. Pruebas negativas de NetworkPolicy

En estas pruebas es normal obtener timeout.

Crear atacante sin etiquetas autorizadas:

```bash
kubectl -n test-qa run attacker \
  --image=nicolaka/netshoot:latest \
  --restart=Never \
  --command -- sleep 3600

kubectl -n test-qa wait --for=condition=Ready pod/attacker --timeout=120s
```

### 14.1 Atacante -> Backend debe fallar

```bash
kubectl -n test-qa exec attacker -- \
  curl -sv --connect-timeout 3 --max-time 5 http://backend:3000/health
```

### 14.2 Atacante -> MongoDB debe fallar

```bash
kubectl -n test-qa exec attacker -- \
  nc -vz -w 3 mongodb 27017
```

### 14.3 Frontend -> MongoDB debe fallar

```bash
kubectl -n test-qa exec frontend-debug -- \
  nc -vz -w 3 mongodb 27017
```

### 14.4 Backend -> Frontend debe fallar

```bash
kubectl -n test-qa exec backend-debug -- \
  curl -sv --connect-timeout 3 --max-time 5 http://frontend:80/
```

### 14.5 Backend publicado externamente no debe existir

```bash
kubectl -n test-qa get ingress
kubectl -n test-qa get service backend -o jsonpath='{.spec.type}{"\n"}'
kubectl -n test-qa get service mongodb -o jsonpath='{.spec.type}{"\n"}'
```

Los dos Services deben ser `ClusterIP` y el único Ingress debe apuntar a `frontend`.

### 14.6 Salida a Internet debe fallar

```bash
kubectl -n test-qa exec frontend-debug -- \
  curl -I --connect-timeout 3 --max-time 5 https://example.com

kubectl -n test-qa exec backend-debug -- \
  curl -I --connect-timeout 3 --max-time 5 https://example.com
```

La resolución DNS puede funcionar, pero la conexión TCP externa debe ser bloqueada por la política egress.

## 15. Inspección de Services y endpoints

```bash
kubectl -n test-qa get svc -o wide
kubectl -n test-qa get endpointslices
kubectl -n test-qa get endpointslice \
  -l kubernetes.io/service-name=frontend -o yaml
kubectl -n test-qa get endpointslice \
  -l kubernetes.io/service-name=backend -o yaml
kubectl -n test-qa get endpointslice \
  -l kubernetes.io/service-name=mongodb -o yaml
```

Comparar selectores:

```bash
kubectl -n test-qa get service backend -o jsonpath='{.spec.selector}{"\n"}'
kubectl -n test-qa get pods --show-labels
```

## 16. Pruebas por ClusterIP

```bash
BACKEND_IP=$(kubectl -n test-qa get svc backend -o jsonpath='{.spec.clusterIP}')
MONGO_IP=$(kubectl -n test-qa get svc mongodb -o jsonpath='{.spec.clusterIP}')

echo "$BACKEND_IP"
echo "$MONGO_IP"

kubectl -n test-qa exec frontend-debug -- \
  curl -sv "http://${BACKEND_IP}:3000/health"

kubectl -n test-qa exec backend-debug -- \
  nc -vz -w 3 "$MONGO_IP" 27017
```

Si por nombre falla pero por IP funciona, revisar CoreDNS. Si ambos fallan, revisar Service, endpoints, puerto y NetworkPolicy.

## 17. Logs y diagnóstico

Logs actuales:

```bash
kubectl -n test-qa logs deployment/frontend --tail=200
kubectl -n test-qa logs deployment/backend --tail=200
kubectl -n test-qa logs deployment/mongodb --tail=200
```

Logs en vivo:

```bash
kubectl -n test-qa logs -f deployment/frontend
kubectl -n test-qa logs -f deployment/backend
kubectl -n test-qa logs -f deployment/mongodb
```

Logs del contenedor anterior:

```bash
kubectl -n test-qa logs deployment/backend --previous
```

Estado de probes:

```bash
kubectl -n test-qa describe deployment frontend
kubectl -n test-qa describe deployment backend
kubectl -n test-qa describe deployment mongodb
```

Procesos y puertos:

```bash
kubectl -n test-qa exec frontend-debug -- curl -sv http://frontend:80/
kubectl -n test-qa exec backend-debug -- curl -sv http://backend:3000/health
kubectl -n test-qa exec backend-debug -- nc -vz mongodb 27017
```

## 18. Probar persistencia MongoDB

Insertar documento:

```bash
MONGO_USER=$(kubectl -n test-qa get secret test-application-secrets \
  -o jsonpath='{.data.MONGO_ROOT_USERNAME}' | base64 --decode)
MONGO_PASS=$(kubectl -n test-qa get secret test-application-secrets \
  -o jsonpath='{.data.MONGO_ROOT_PASSWORD}' | base64 --decode)

kubectl -n test-qa exec deployment/mongodb -- \
  mongosh --quiet \
  --username "$MONGO_USER" \
  --password "$MONGO_PASS" \
  --authenticationDatabase admin \
  testdb \
  --eval 'db.pruebas.insertOne({mensaje:"persistencia-ok", fecha:new Date()})'
```

Recrear MongoDB:

```bash
kubectl -n test-qa rollout restart deployment/mongodb
kubectl -n test-qa rollout status deployment/mongodb --timeout=240s
```

Consultar documento:

```bash
kubectl -n test-qa exec deployment/mongodb -- \
  mongosh --quiet \
  --username "$MONGO_USER" \
  --password "$MONGO_PASS" \
  --authenticationDatabase admin \
  testdb \
  --eval 'db.pruebas.find().toArray()'
```

## 19. Escalado y balanceo

Escalar frontend y backend:

```bash
kubectl -n test-qa scale deployment/frontend --replicas=2
kubectl -n test-qa scale deployment/backend --replicas=2
kubectl -n test-qa rollout status deployment/frontend
kubectl -n test-qa rollout status deployment/backend
kubectl -n test-qa get pods -o wide
kubectl -n test-qa get endpointslice
```

No escalar este MongoDB simple a varias réplicas; para ello se necesita un replica set o un operador.

Restaurar:

```bash
kubectl -n test-qa scale deployment/frontend --replicas=1
kubectl -n test-qa scale deployment/backend --replicas=1
```

## 20. Actualizar imágenes

Reconstruir:

```bash
minikube image build -p test-lab -t test-backend:local /ruta/a/tu/backend
```

Como la etiqueta no cambia y `imagePullPolicy` es `Never`, reiniciar:

```bash
kubectl -n test-qa rollout restart deployment/backend
kubectl -n test-qa rollout status deployment/backend
```

Mejor práctica: usar etiquetas versionadas:

```bash
minikube image build -p test-lab -t test-backend:v2 /ruta/a/tu/backend
kubectl -n test-qa set image deployment/backend backend=test-backend:v2
kubectl -n test-qa rollout status deployment/backend
kubectl -n test-qa rollout history deployment/backend
```

Rollback:

```bash
kubectl -n test-qa rollout undo deployment/backend
```

## 21. Dashboard

```bash
minikube dashboard -p test-lab
```

Obtener URL sin abrir navegador:

```bash
minikube dashboard -p test-lab --url
```

## 22. Limpieza de pods de prueba

```bash
kubectl -n test-qa delete pod frontend-debug backend-debug attacker --ignore-not-found
```

## 23. Detener, iniciar y eliminar

Detener conservando datos:

```bash
minikube stop -p test-lab
```

Volver a iniciar:

```bash
minikube start -p test-lab
```

Eliminar namespace:

```bash
kubectl delete namespace test-qa
```

Eliminar cluster completo:

```bash
minikube delete -p test-lab
```

Eliminar todos los perfiles:

```bash
minikube delete --all --purge
```

## 24. Problemas frecuentes

### ImagePullBackOff / ErrImageNeverPull

```bash
minikube image ls -p test-lab | grep test-
kubectl -n test-qa describe pod -l app=frontend
```

Reconstruir o cargar la imagen dentro del perfil correcto.

### Backend no queda Ready

```bash
kubectl -n test-qa logs deployment/backend
curl http://localhost:3000/health
```

Confirmar que `/health` existe y NestJS escucha en `0.0.0.0:3000`.

### ExternalSecret no crea el Secret

```bash
kubectl -n test-qa describe secretstore test-local-secret-store
kubectl -n test-qa describe externalsecret test-application-secrets
kubectl -n external-secrets logs deployment/external-secrets --tail=200
```

### Ingress devuelve 404

```bash
kubectl -n test-qa describe ingress test-frontend
kubectl -n ingress-nginx logs deployment/ingress-nginx-controller --tail=200
kubectl -n test-qa get endpointslice -l kubernetes.io/service-name=frontend
```

Usar el encabezado Host para aislar DNS local:

```bash
curl -v -H 'Host: test.local' "http://$(minikube ip -p test-lab)/"
```

### Service sin endpoints

```bash
kubectl -n test-qa get pods --show-labels
kubectl -n test-qa get svc backend -o yaml
kubectl -n test-qa get endpointslice -l kubernetes.io/service-name=backend
```

Revisar que el selector `app: backend` coincida con el pod.

### DNS no funciona

```bash
kubectl -n kube-system get pods -l k8s-app=kube-dns
kubectl -n kube-system logs -l k8s-app=kube-dns --tail=200
kubectl -n test-qa exec frontend-debug -- cat /etc/resolv.conf
```

### PVC Pending

```bash
kubectl get storageclass
kubectl -n test-qa describe pvc mongodb-data
minikube addons list -p test-lab | grep storage
```

### NetworkPolicy parece no funcionar

```bash
kubectl -n test-qa get networkpolicy
kubectl get pods -n kube-system | grep -i calico
kubectl -n test-qa describe networkpolicy default-deny-all
```

El cluster debe utilizar un CNI que implemente NetworkPolicy.

## 25. Comandos de inspección rápida

```bash
kubectl config current-context
kubectl config get-contexts
kubectl api-resources
kubectl -n test-qa get all
kubectl -n test-qa get ingress,pvc,networkpolicy,secretstore,externalsecret
kubectl -n test-qa top pods
kubectl top nodes
minikube ssh -p test-lab
minikube logs -p test-lab
```

`kubectl top` requiere metrics-server:

```bash
minikube addons enable metrics-server -p test-lab
kubectl -n kube-system rollout status deployment/metrics-server --timeout=180s
```
