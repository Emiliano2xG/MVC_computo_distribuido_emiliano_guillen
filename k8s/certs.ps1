# Genera CA + un certificado por servicio (SAN = DNS del Service de Kubernetes).
# Misma idea que el lab de clase K8_Lab/certs.sh: OpenSSL, TLS 1.3, mTLS.
# Uso:  powershell -File k8s\certs.ps1

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
if (-not $root) { $root = (Get-Location).Path }
$dir = Join-Path $root "k8s\certs"
New-Item -ItemType Directory -Force -Path $dir | Out-Null

function OpenSSLExe {
    $cands = @(
        "openssl",
        "$env:ProgramFiles\Git\usr\bin\openssl.exe",
        "$env:ProgramFiles(x86)\Git\usr\bin\openssl.exe"
    )
    foreach ($c in $cands) {
        $cmd = Get-Command $c -ErrorAction SilentlyContinue
        if ($cmd) { return $cmd.Source }
        if (Test-Path $c) { return $c }
    }
    throw "No se encontro openssl. Instala Git for Windows o OpenSSL."
}

$ossl = OpenSSLExe
Write-Host "openssl: $ossl"

& $ossl genrsa -out "$dir\ca.key" 4096
& $ossl req -new -x509 -days 3650 -key "$dir\ca.key" -out "$dir\ca.crt" -subj "/CN=HorariosUP-CA"

$servicios = @("alumnos", "materias", "inscripciones")
foreach ($s in $servicios) {
    $ext = @"
basicConstraints=CA:FALSE
keyUsage=digitalSignature,keyEncipherment
extendedKeyUsage=serverAuth,clientAuth
subjectAltName=DNS:$s,DNS:$s.horarios.svc,DNS:$s.horarios.svc.cluster.local,DNS:localhost
"@
    $extFile = Join-Path $dir "$s.ext"
    Set-Content -Path $extFile -Value $ext -Encoding ascii

    & $ossl genrsa -out "$dir\$s.key" 2048
    & $ossl req -new -key "$dir\$s.key" -out "$dir\$s.csr" -subj "/CN=$s"
    & $ossl x509 -req -days 365 -in "$dir\$s.csr" -CA "$dir\ca.crt" -CAkey "$dir\ca.key" `
        -CAcreateserial -out "$dir\$s.crt" -extfile $extFile
    Remove-Item "$dir\$s.csr", $extFile -ErrorAction SilentlyContinue
}

Remove-Item "$dir\ca.srl" -ErrorAction SilentlyContinue
Write-Host "Certificados en $dir"
Get-ChildItem $dir | Select-Object Name, Length
