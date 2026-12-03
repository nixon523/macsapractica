param(
    [switch]$UseLanIp,
    [int]$Port = 3000
)

$ErrorActionPreference = 'Stop'

function Find-Adb {
    $cmd = Get-Command adb -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    $sdkAdb = Join-Path $env:LOCALAPPDATA 'Android\Sdk\platform-tools\adb.exe'
    if (Test-Path $sdkAdb) { return $sdkAdb }
    throw 'No se encontró adb.exe. Verifica Android SDK Platform-Tools.'
}

$adb = Find-Adb
Write-Host "Usando ADB: $adb" -ForegroundColor Cyan

$rawDevices = & $adb devices
$connectedIds = @()
foreach ($line in $rawDevices) {
    if ($line -match '^([^\s]+)\s+device$') {
        $connectedIds += $matches[1]
    } elseif ($line -match '^([^\s]+)\s+unauthorized$') {
        Write-Warning "El dispositivo $($matches[1]) está no autorizado. Acepta el diálogo de depuración USB en el teléfono."
    }
}

if ($connectedIds.Count -eq 0) {
    throw 'No hay ningún teléfono o emulador Android autorizado conectado por ADB.'
}

$deviceId = $connectedIds[0]
Write-Host "Dispositivo detectado: $deviceId" -ForegroundColor Green

try {
    $health = Invoke-WebRequest -Uri "http://localhost:$Port/api/salud" -UseBasicParsing -TimeoutSec 3
    Write-Host "API local activa en http://localhost:$Port/api (HTTP $($health.StatusCode))." -ForegroundColor Green
} catch {
    Write-Warning "No se detectó macsa-api respondiendo en http://localhost:$Port/api/salud. Asegúrate de iniciarla antes de iniciar sesión."
}

if ($UseLanIp) {
    $ip = (Get-NetIPAddress -AddressFamily IPv4 |
        Where-Object {
            $_.IPAddress -notlike '127.*' -and
            $_.IPAddress -notlike '169.254.*' -and
            $_.InterfaceAlias -notmatch 'VirtualBox|vEthernet|Loopback'
        } |
        Sort-Object InterfaceMetric |
        Select-Object -First 1 -ExpandProperty IPAddress)
    if (-not $ip) {
        throw 'No se pudo detectar una IP LAN IPv4 activa en este equipo.'
    }
    $apiUrl = "http://${ip}:${Port}/api"
    Write-Host "Lanzando en modo Red Local LAN: $apiUrl" -ForegroundColor Yellow
    flutter run -d $deviceId "--dart-define=API_URL=$apiUrl"
} else {
    & $adb -s $deviceId reverse "tcp:$Port" "tcp:$Port"
    Write-Host "Túnel USB activo: teléfono 127.0.0.1:$Port -> PC localhost:$Port" -ForegroundColor Green
    flutter run -d $deviceId
}
