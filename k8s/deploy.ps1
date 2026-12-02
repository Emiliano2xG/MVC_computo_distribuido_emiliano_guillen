# Despliega Horarios UP en un cluster local (Minikube, como en clase, o Docker Desktop).
# Uso, desde la raiz del repo:
#   powershell -ExecutionPolicy Bypass -File k8s\deploy.ps1

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
if (-not (Test-Path (Join-Path $root "docker-compose.yml"))) {
    $root = (Get-Location).Path
}
Set-Location $root

function Need($cmd) {
    if (-not (Get-Command $cmd -ErrorAction SilentlyContinue)) {
        throw "Falta '$cmd' en el PATH."
    }
}
Need kubectl

$usaMinikube = [bool](Get-Command minikube -ErrorAction SilentlyContinue)
if ($usaMinikube) {
    Write-Host "==> minikube (lab de clase)"
    minikube status | Out-Null
} else {
    Write-Host "==> kubectl sin minikube (Docker Desktop Kubernetes u otro cluster)"
}

Write-Host "==> certificados mTLS"
powershell -ExecutionPolicy Bypass -File (Join-Path $root "k8s\certs.ps1")

if ($env:SKIP_BUILD -eq "1") {
    Write-Host "==> imagenes (SKIP_BUILD=1, se reutilizan las que ya estan en Minikube)"
} else {
    Write-Host "==> imagenes"
    function Build([string]$name, [string]$dockerfile, [string]$context) {
        # Minikube 1.39 usa containerd: image build falla en silencio en Windows.
        # Se construye con Docker Desktop y se carga al cluster.
        Need docker
        docker build -t "${name}:latest" -f $dockerfile $context
        if ($LASTEXITCODE -ne 0) { throw "Fallo docker build de $name" }
        if ($usaMinikube) {
            minikube image load "${name}:latest"
            if ($LASTEXITCODE -ne 0) { throw "Fallo minikube image load de $name" }
        }
    }
    Build "alumnos" "servicios\alumnos\Dockerfile" "servicios"
    Build "materias" "servicios\materias\Dockerfile" "servicios"
    Build "inscripciones" "servicios\inscripciones\Dockerfile" "servicios"
    Build "notificaciones" "servicios\notificaciones\Dockerfile" "servicios"
    Build "frontend" "frontend\Dockerfile" "frontend"
}

Need docker
Write-Host "==> imagen apache/kafka (igual que compose)"
docker pull apache/kafka:4.0.0
if ($LASTEXITCODE -ne 0) { throw "Fallo docker pull de apache/kafka:4.0.0" }
if ($usaMinikube) {
    minikube image load apache/kafka:4.0.0
    if ($LASTEXITCODE -ne 0) { throw "Fallo minikube image load de apache/kafka:4.0.0" }
}

Write-Host "==> namespace y configmaps"
kubectl apply -f k8s\namespace.yaml
kubectl -n horarios create configmap postgres-schema --from-file=schema.sql=database\schema.sql --dry-run=client -o yaml | kubectl apply -f -
kubectl -n horarios create configmap gateway-nginx --from-file=k8s\configs\gateway-nginx.conf --dry-run=client -o yaml | kubectl apply -f -
kubectl -n horarios create configmap prometheus-config --from-file=prometheus.yml=k8s\configs\prometheus.yml --dry-run=client -o yaml | kubectl apply -f -
kubectl -n horarios create configmap loki-config --from-file=loki.yaml=k8s\configs\loki.yaml --dry-run=client -o yaml | kubectl apply -f -
kubectl -n horarios create configmap promtail-config --from-file=promtail.yaml=k8s\configs\promtail.yaml --dry-run=client -o yaml | kubectl apply -f -
kubectl -n horarios create configmap grafana-datasources --from-file=datasources.yaml=k8s\configs\grafana-datasources.yaml --dry-run=client -o yaml | kubectl apply -f -
kubectl -n horarios create configmap grafana-dashboards --from-file=horarios.json=observabilidad\grafana\dashboards\horarios.json --dry-run=client -o yaml | kubectl apply -f -

Write-Host "==> secrets mTLS"
$cert = Join-Path $root "k8s\certs"
foreach ($s in @("alumnos", "materias", "inscripciones")) {
    kubectl -n horarios create secret generic "tls-$s" `
        --from-file=tls.crt="$cert\$s.crt" `
        --from-file=tls.key="$cert\$s.key" `
        --from-file=ca.crt="$cert\ca.crt" `
        --dry-run=client -o yaml | kubectl apply -f -
}

Write-Host "==> manifiestos"
kubectl apply -f k8s\postgres.yaml
kubectl apply -f k8s\observability.yaml
kubectl -n horarios delete job kafka-init --ignore-not-found
kubectl apply -f k8s\kafka.yaml
Write-Host "==> esperando Kafka y tópicos"
kubectl -n horarios rollout status deploy/kafka --timeout=240s
kubectl -n horarios wait --for=condition=complete job/kafka-init --timeout=180s
kubectl apply -f k8s\alumnos.yaml
kubectl apply -f k8s\materias.yaml
kubectl apply -f k8s\inscripciones.yaml
kubectl apply -f k8s\notificaciones.yaml
kubectl apply -f k8s\gateway.yaml
kubectl apply -f k8s\frontend.yaml

Write-Host "==> esperando pods"
kubectl -n horarios rollout status deploy/postgres --timeout=180s
kubectl -n horarios rollout status deploy/alumnos --timeout=180s
kubectl -n horarios rollout status deploy/materias --timeout=180s
kubectl -n horarios rollout status deploy/inscripciones --timeout=180s
kubectl -n horarios rollout status deploy/notificaciones --timeout=180s
kubectl -n horarios rollout status deploy/gateway --timeout=120s
kubectl -n horarios rollout status deploy/frontend --timeout=120s
kubectl -n horarios rollout status deploy/prometheus --timeout=180s
kubectl -n horarios rollout status deploy/loki --timeout=180s
kubectl -n horarios rollout status deploy/jaeger --timeout=180s
kubectl -n horarios rollout status deploy/grafana --timeout=180s
kubectl -n horarios rollout status daemonset/promtail --timeout=120s

Write-Host ""
Write-Host "ReplicaSets (3 microservicios x 3 replicas):"
kubectl -n horarios get rs
Write-Host ""
Write-Host "Pods:"
kubectl -n horarios get pods -o wide
Write-Host ""
if ($usaMinikube) {
    $ip = minikube ip
    Write-Host "NodePorts en ${ip} (en Windows/Docker suele NO alcanzarse)."
    Write-Host "Para presentar, deja este tunel abierto:"
    Write-Host "  powershell -ExecutionPolicy Bypass -File k8s\tunel.ps1"
    Write-Host "Pagina:     http://127.0.0.1:30000"
    Write-Host "API:        http://127.0.0.1:30080/heartbeat"
    Write-Host "Grafana:    http://127.0.0.1:30300   (admin/admin, 3 pilares)"
    Write-Host "Jaeger:     http://127.0.0.1:30686"
} else {
    Write-Host "Pagina:     http://localhost:30000"
    Write-Host "API:        http://localhost:30080/heartbeat"
    Write-Host "Grafana:    http://localhost:30300"
    Write-Host "Jaeger:     http://localhost:30686"
}
Write-Host ""
Write-Host "Para borrar:  kubectl delete namespace horarios"
