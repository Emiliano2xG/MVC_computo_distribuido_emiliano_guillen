# Abre localhost:30000 / 30080 / 30300 / 30686 hacia Minikube.
# En Windows con driver Docker el NodePort 192.168.49.2 no se alcanza;
# hay que dejar este script corriendo mientras presentas.
$ErrorActionPreference = "Stop"
$jobs = @(
    @{ n = "frontend"; loc = 30000; svc = "frontend"; port = 80 },
    @{ n = "gateway";  loc = 30080; svc = "gateway";  port = 8000 },
    @{ n = "grafana";  loc = 30300; svc = "grafana";  port = 3000 },
    @{ n = "jaeger";   loc = 30686; svc = "jaeger";   port = 16686 }
)
$procs = @()
foreach ($j in $jobs) {
    Write-Host ("tunel http://127.0.0.1:{0}  ->  {1}:{2}" -f $j.loc, $j.svc, $j.port)
    $procs += Start-Process -FilePath "kubectl" -ArgumentList @(
        "-n", "horarios", "port-forward", "--address", "127.0.0.1",
        "svc/$($j.svc)", "$($j.loc):$($j.port)"
    ) -PassThru -WindowStyle Hidden
}
Write-Host ""
Write-Host "Pagina:  http://127.0.0.1:30000"
Write-Host "API:     http://127.0.0.1:30080/heartbeat"
Write-Host "Grafana: http://127.0.0.1:30300   (admin/admin)"
Write-Host "Jaeger:  http://127.0.0.1:30686"
Write-Host ""
Write-Host "Ctrl+C para cerrar los tuneles."
try {
    while ($true) { Start-Sleep -Seconds 3600 }
} finally {
    $procs | ForEach-Object { Stop-Process -Id $_.Id -Force -ErrorAction SilentlyContinue }
}
