# Windows PowerShell 5.1+. Ejecutar desde RadioJugoseo-Deploy instalado.
[CmdletBinding()]
param(
    [ValidateSet('Swagger','CerrarSwagger','Testing')][string]$Modo='Swagger',
    [ValidateSet('frontend','usuarios','programas','tienda','gateway','todos')][string]$Modulo='todos',
    [string]$Ruta=(Get-Location).Path,
    [string]$Salida=(Join-Path $env:USERPROFILE 'Downloads\RadioJugoseo-Defensa')
)
$ErrorActionPreference='Stop'
Set-StrictMode -Version 2.0
$utf8=[System.Text.UTF8Encoding]::new($false)
function Run-Docker([string[]]$Arguments) {
    & docker @Arguments
    if ($LASTEXITCODE -ne 0) { throw "Docker fallo (codigo $LASTEXITCODE)." }
}
function Get-DockerLabel([string]$Id,[string]$Name) {
    # Avoid embedded double quotes in native-command arguments on PowerShell 5.1.
    $raw = & docker inspect --format '{{json .Config.Labels}}' $Id
    if ($LASTEXITCODE -ne 0 -or -not $raw) { throw 'No se pudieron consultar las etiquetas del contenedor.' }
    $labels = ConvertFrom-Json -InputObject ($raw -join "`n")
    if ($null -eq $labels) { return $null }
    $prop = $labels.PSObject.Properties[$Name]
    if ($null -eq $prop) { return $null }
    return [string]$prop.Value
}
if (-not (Get-Command docker -ErrorAction SilentlyContinue)) { throw 'Se requiere Docker Desktop.' }
if ($env:DOCKER_HOST -or $env:DOCKER_CONTEXT) { throw 'Usa el contexto local de Docker Desktop, sin DOCKER_HOST ni DOCKER_CONTEXT.' }
$endpoint=& docker context inspect --format '{{.Endpoints.docker.Host}}'
if ($LASTEXITCODE -ne 0 -or "$endpoint" -notmatch '^npipe:') { throw 'Selecciona Docker Desktop local.' }
$os=& docker info --format '{{.OSType}}'
if ($LASTEXITCODE -ne 0 -or "$os" -ne 'linux') { throw 'Inicia Docker Desktop con contenedores Linux.' }
$root=(Resolve-Path -LiteralPath $Ruta).Path
$marker=Join-Path $root '.instalacion.json'
if (-not (Test-Path -LiteralPath $marker)) { throw 'Ejecuta desde una carpeta instalada mediante instalar.ps1, o indica -Ruta.' }
$state=ConvertFrom-Json ([IO.File]::ReadAllText($marker,$utf8))
if ($state.completado -ne $true -or $state.ruta -ne $root -or $state.proyecto -notmatch '^[a-z0-9][a-z0-9_-]+$' -or $state.proyecto -eq 'radiojugoseo-cloud') { throw 'La instalacion local no coincide o no esta validada.' }
$project=[string]$state.proyecto
$proxy="${project}-swagger-defensa"
$label="radiojugoseo.defensa=$project"
$existing=@(& docker ps -aq --filter "name=^/${proxy}$")
if ($LASTEXITCODE -ne 0) { throw 'No se pudo consultar Docker.' }
if ($existing.Count -gt 0) {
    $owner=Get-DockerLabel -Id $existing[0] -Name 'radiojugoseo.defensa'
    if ("$owner" -ne $project) { throw 'Existe un contenedor con el mismo nombre que no pertenece a esta demostracion.' }
}
if ($Modo -eq 'CerrarSwagger') {
    if ($existing.Count -gt 0) { Run-Docker @('stop',$proxy) }
    Write-Host 'Acceso temporal de Swagger cerrado. La aplicacion sigue intacta.'
    return
}
New-Item -ItemType Directory -Path $Salida -Force | Out-Null
$stamp=(Get-Date -Format 'yyyyMMdd-HHmmss')+'-'+[Guid]::NewGuid().ToString('N').Substring(0,6)
if ($Modo -eq 'Swagger') {
    $services=@(@{Name='usuarios';Port=8081;Local=8181},@{Name='programas';Port=8082;Local=8182},@{Name='tienda';Port=8083;Local=8183})
    foreach ($s in $services) {
        $ids=@(& docker ps -q --filter "label=com.docker.compose.project=$project" --filter "label=com.docker.compose.service=$($s.Name)")
        if ($LASTEXITCODE -ne 0 -or $ids.Count -ne 1) { throw "El servicio $($s.Name) no esta activo. Inicia la instalacion local." }
        $dir=Get-DockerLabel -Id $ids[0] -Name 'com.docker.compose.project.working_dir'
        if ("$dir" -ne $root) { throw 'El contenedor pertenece a otra carpeta.' }
    }
    $out=Join-Path $Salida "Swagger-$stamp"
    New-Item -ItemType Directory -Path $out | Out-Null
    if ($existing.Count -eq 0) {
        $config=Join-Path $out 'proxy-local.conf'
        $blocks=foreach ($s in $services) {
            $listener=[Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback,[int]$s.Local)
            try {$listener.Start()} catch {throw "Puerto $($s.Local) ocupado."} finally {$listener.Stop()}
            @"
server {
    listen $($s.Port);
    server_name localhost;
    location / {
        proxy_pass http://$($s.Name):$($s.Port);
        proxy_http_version 1.1;
        proxy_set_header Host `$http_host;
        proxy_set_header X-Forwarded-Host `$http_host;
        proxy_set_header X-Forwarded-Proto `$scheme;
    }
}
"@
        }
        [IO.File]::WriteAllText($config,($blocks -join "`n"),$utf8)
        $run=@('run','--rm','-d','--name',$proxy,'--label',$label,'--network',"${project}_default",'--mount',"type=bind,source=$config,target=/etc/nginx/conf.d/default.conf,readonly")
        foreach ($s in $services) {$run+=@('-p',"127.0.0.1:$($s.Local):$($s.Port)")}
        Run-Docker ($run+@('nginx:stable-alpine'))
    }
    $links=@()
    foreach ($s in $services) {
        $url="http://localhost:$($s.Local)"
        $folder=Join-Path $out $s.Name
        New-Item -ItemType Directory -Path $folder | Out-Null
        $json=Join-Path $folder 'openapi.json'
        $ok=$false
        for ($i=0;$i -lt 15;$i++) {
            try {
                Invoke-WebRequest -Uri "$url/v3/api-docs" -UseBasicParsing -TimeoutSec 10 -OutFile $json
                $spec=ConvertFrom-Json ([IO.File]::ReadAllText($json,$utf8))
                if (-not $spec.openapi -or -not $spec.paths) {throw 'OpenAPI invalido.'}
                $ok=$true;break
            } catch {Start-Sleep -Seconds 2}
        }
        if (-not $ok) {throw "Swagger no responde para $($s.Name). Revisa docker logs $proxy."}
        # Copia navegable sin servidor ni CDN; las solicitudes de Try it out se desactivan.
        foreach ($asset in @('swagger-ui.css','swagger-ui-bundle.js')) {
            Invoke-WebRequest -Uri "$url/swagger-ui/$asset" -UseBasicParsing -TimeoutSec 30 -OutFile (Join-Path $folder $asset)
        }
        $b64=[Convert]::ToBase64String([IO.File]::ReadAllBytes($json))
        $html=@"
<!doctype html><html lang="es"><head><meta charset="utf-8"><title>RadioJugoseo - $($s.Name) - OpenAPI</title><link rel="stylesheet" href="swagger-ui.css"></head><body><div style="padding:12px;font-family:Arial;background:#eef2f6">Copia de documentacion OpenAPI de RadioJugoseo - $($s.Name). Solo consulta, sin ejecucion de solicitudes. <a href="openapi.json">JSON original</a>.</div><div id="swagger-ui"></div><script src="swagger-ui-bundle.js"></script><script>const spec=JSON.parse(new TextDecoder('utf-8').decode(Uint8Array.from(atob('$b64'),c=>c.charCodeAt(0)))); SwaggerUIBundle({spec:spec,dom_id:'#swagger-ui',supportedSubmitMethods:[],validatorUrl:null});</script></body></html>
"@
        [IO.File]::WriteAllText((Join-Path $folder 'index.html'),$html,$utf8)
        $links+="<li><a href='$($s.Name)/index.html'>$($s.Name)</a></li>"
        Write-Host "SWAGGER OK: $url/swagger-ui/index.html" -ForegroundColor Green
        Start-Process "$url/swagger-ui/index.html"
    }
    [IO.File]::WriteAllText((Join-Path $out 'index.html'),"<!doctype html><meta charset='utf-8'><title>RadioJugoseo - Swagger</title><h1>RadioJugoseo - Swagger (consulta sin conexion)</h1><ul>$($links -join '')</ul>",$utf8)
    Write-Host "Copia offline: $out\index.html"
    Write-Host 'Conserva la carpeta completa para abrirla en otro equipo. Para cerrar el proxy: -Modo CerrarSwagger.'
    return
}
$modules=if ($Modulo -eq 'todos') {@('frontend','usuarios','programas','tienda','gateway')} else {@($Modulo)}
$out=Join-Path $Salida "Testing-$stamp"
New-Item -ItemType Directory -Path $out | Out-Null
$links=@()
foreach ($m in $modules) {
    $source=Join-Path $root "sources\$m"
    if (-not (Test-Path -LiteralPath $source)) {throw "Faltan las fuentes de $m."}
    $dest=Join-Path $out $m
    New-Item -ItemType Directory -Path $dest | Out-Null
    $run=@('run','--rm','--mount',"type=bind,source=$source,target=/fuentes,readonly",'--mount',"type=bind,source=$dest,target=/evidencias")
    Write-Host "=== TESTING: $m ===" -ForegroundColor Cyan
    if ($m -eq 'frontend') {
        $cmd='set -e; set -o pipefail; mkdir -p /tmp/proyecto; cp -a /fuentes/. /tmp/proyecto/; cd /tmp/proyecto; npm ci 2>&1 | tee /evidencias/dependencias.log; npm run test:coverage 2>&1 | tee /evidencias/ejecucion.log; cp -a coverage /evidencias/'
        Run-Docker ($run+@('--mount','type=volume,source=radiojugoseo-defensa-npm,target=/root/.npm','node:22-bookworm-slim','bash','-c',$cmd))
        $report=Join-Path $dest 'coverage\index.html'
        $links+="<li><a href='$m/coverage/index.html'>$m - V8</a> - <a href='$m/ejecucion.log'>registro</a></li>"
    } else {
        # Las suites del repositorio usan H2 o servidores simulados. Sin .env real ni red del despliegue.
        $cmd='set -e; set -o pipefail; mkdir -p /tmp/proyecto; cp -a /fuentes/. /tmp/proyecto/; cd /tmp/proyecto; mvn -B clean verify 2>&1 | tee /evidencias/ejecucion.log; cp -a target/site/jacoco /evidencias/; cp -a target/surefire-reports /evidencias/'
        Run-Docker ($run+@('--mount','type=volume,source=radiojugoseo-defensa-maven,target=/root/.m2','maven:3.9-eclipse-temurin-17','bash','-c',$cmd))
        $report=Join-Path $dest 'jacoco\index.html'
        $links+="<li><a href='$m/jacoco/index.html'>$m - JaCoCo</a> - <a href='$m/ejecucion.log'>registro</a></li>"
    }
    if (-not (Test-Path -LiteralPath $report)) {throw "No se genero el reporte de $m."}
    Write-Host "REPORTE OK: $report" -ForegroundColor Green
    if ($Modulo -ne 'todos') {Start-Process $report}
}
[IO.File]::WriteAllText((Join-Path $out 'index.html'),"<!doctype html><meta charset='utf-8'><title>RadioJugoseo - Testing</title><h1>RadioJugoseo - Resultados de pruebas</h1><p>Ejecucion local aislada. No incluye la validacion adicional sobre MySQL real ni pruebas manuales AWS.</p><ul>$($links -join '')</ul>",$utf8)
Write-Host "Reportes y logs: $out" -ForegroundColor Green
Start-Process (Join-Path $out 'index.html')
