# Windows PowerShell 5.1+. Ejecutar desde el repositorio RadioJugoseo-Deploy.
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0
$root = $PSScriptRoot
Set-Location -LiteralPath $root
$installer = Join-Path $root 'instalar.ps1'
$defense = Join-Path $root 'defensa-radiojugoseo.ps1'
$marker = Join-Path $root '.instalacion.json'
$envFile = Join-Path $root '.env'
$compose = Join-Path $root 'compose.yaml'
foreach ($file in @($installer,$defense,$compose)) {
    if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { throw "Falta $file. Usa el repositorio Deploy completo." }
}
if (-not (Get-Command docker -ErrorAction SilentlyContinue)) { throw 'Se requiere Docker Desktop instalado y activo.' }
if ($env:DOCKER_HOST -or $env:DOCKER_CONTEXT) { throw 'Usa Docker Desktop local sin DOCKER_HOST ni DOCKER_CONTEXT.' }
$endpoint = & docker context inspect --format '{{.Endpoints.docker.Host}}'
if ($LASTEXITCODE -ne 0 -or "$endpoint" -notmatch '^npipe:') { throw 'Selecciona Docker Desktop local.' }
$os = & docker info --format '{{.OSType}}'
if ($LASTEXITCODE -ne 0 -or "$os" -ne 'linux') { throw 'Inicia Docker Desktop con contenedores Linux.' }
foreach ($name in @('MYSQL_ROOT_PASSWORD','DB_PASSWORD','JWT_SECRET','LOCAL_PORT','COMPOSE_FILE','COMPOSE_PROFILES','COMPOSE_ENV_FILES')) {
    if (Test-Path "Env:$name") { throw "Variable $name presente. Abre una terminal limpia." }
}
if (-not (Test-Path -LiteralPath $marker)) {
    Write-Host 'Primera instalacion local...' -ForegroundColor Cyan
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $installer
    if ($LASTEXITCODE -ne 0) { throw 'La instalacion no termino correctamente. Revisa el error anterior.' }
} else {
    $state = ConvertFrom-Json ([IO.File]::ReadAllText($marker))
    if ($state.ruta -ne $root -or $state.proyecto -notmatch '^[a-z0-9][a-z0-9_-]+$' -or $state.proyecto -eq 'radiojugoseo-cloud') { throw 'La instalacion no pertenece a esta carpeta local.' }
    if ($state.completado -ne $true) { throw 'Instalacion incompleta. Revisa el error anterior y usa instalar.ps1 -Reanudar con su proyecto y puerto originales.' }
    foreach ($path in @('.env','.env.demo','sources','mysql\init')) {
        if (-not (Test-Path -LiteralPath (Join-Path $root $path))) { throw "Falta $path. No se regeneraran secretos ni datos." }
    }
    $project = [string]$state.proyecto
    $ids = @(& docker ps -aq --filter "label=com.docker.compose.project=$project")
    if ($LASTEXITCODE -ne 0) { throw 'No se pudieron consultar contenedores.' }
    foreach ($id in $ids) {
        $raw = & docker inspect --format '{{json .Config.Labels}}' $id
        if ($LASTEXITCODE -ne 0 -or -not $raw) { throw 'No se pudieron leer las etiquetas de Docker.' }
        $labels = ConvertFrom-Json ($raw -join "`n")
        if ($labels.'com.docker.compose.project.working_dir' -ne $root) { throw 'El proyecto pertenece a otra carpeta.' }
    }
    $volumes = @(& docker volume ls -q)
    if ($LASTEXITCODE -ne 0 -or $volumes -notcontains "${project}_datos_mysql") { throw 'No existe el volumen original. No se creara una base nueva automaticamente.' }
    Write-Host 'Iniciando instalacion existente (conserva datos y claves)...' -ForegroundColor Cyan
    & docker compose --project-directory $root --env-file $envFile -p $project -f $compose up -d
    if ($LASTEXITCODE -ne 0) { throw 'No se pudo iniciar Docker Compose.' }
}
$state = ConvertFrom-Json ([IO.File]::ReadAllText($marker))
if ($state.completado -ne $true -or $state.ruta -ne $root) { throw 'Instalacion no validada.' }
$url = "http://localhost:$($state.puerto)"
$ready = $false
$limit = (Get-Date).AddMinutes(5)
while ((Get-Date) -lt $limit) {
    try {
        foreach ($path in @('/','/api/v1/programas','/api/v1/productos')) {
            $null = Invoke-WebRequest -Uri "$url$path" -UseBasicParsing -TimeoutSec 5
        }
        $ready = $true; break
    } catch { Start-Sleep -Seconds 3 }
}
if (-not $ready) { throw 'La aplicacion no responde. Revisa docker compose logs.' }
Write-Host "APLICACION LISTA: $url" -ForegroundColor Green
Start-Process $url
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $defense -Modo Swagger -Ruta $root
if ($LASTEXITCODE -ne 0) { throw 'La aplicacion sigue activa, pero Swagger no pudo iniciarse. Revisa el error anterior.' }
Write-Host 'DEFENSA LISTA: aplicacion y Swagger.' -ForegroundColor Green
Write-Host "Credenciales locales (no publicar): $(Join-Path $root '.env.demo')"
Write-Host 'Testing bajo demanda: powershell.exe -ExecutionPolicy Bypass -File .\defensa-radiojugoseo.ps1 -Modo Testing'
