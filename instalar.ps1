# Instalacion local de RadioJugoseo. Windows PowerShell 5.1 o superior.
[CmdletBinding()]
param(
    [ValidatePattern('^[a-z0-9][a-z0-9_-]+$')][string]$Proyecto = 'radiojugoseo',
    [ValidateRange(1024,65535)][int]$Puerto = 8090,
    [switch]$Reanudar
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0
Set-Location -LiteralPath $PSScriptRoot
$root = $PSScriptRoot
$utf8 = New-Object System.Text.UTF8Encoding($false, $true)
$marker = Join-Path $root '.instalacion.json'
$envFile = Join-Path $root '.env'
$demoFile = Join-Path $root '.env.demo'
$composeFile = Join-Path $root 'compose.yaml'
$baseUrl = "http://localhost:$Puerto"
$composeArgs = @('compose','--project-directory',$root,'--env-file',$envFile,'-p',$Proyecto,'-f',$composeFile)
$repos = @(
    @{Name='usuarios'; Repo='microservicio-usuarios'; Sha='35988acf3feca3b84cb29bd7c41843277c8a06b5'},
    @{Name='programas'; Repo='MicroServicio-Programas'; Sha='1166bf0ffda924116877df34953af7fe831d2911'},
    @{Name='tienda'; Repo='microservicio-tienda'; Sha='c90376086ef067070205d86d682a15317fdd0481'},
    @{Name='gateway'; Repo='RadioJugoseo-API-Gateway'; Sha='ed567ef2d0985ad7fdaff5749fb019b8ba23c920'},
    @{Name='frontend'; Repo='RadioJugoseo-Frontend'; Sha='b05f775f93c484d896f1452d16035e3f07411ad1'}
)
function Invoke-Native {
    param([string]$Exe,[string[]]$Arguments)
    & $Exe @Arguments
    if ($LASTEXITCODE -ne 0) { throw "$Exe fallo (codigo $LASTEXITCODE)." }
}
function Invoke-Compose {
    param([string[]]$Arguments)
    Invoke-Native -Exe docker -Arguments ($composeArgs + $Arguments)
}
function New-RandomBytes {
    param([int]$Length)
    $b = New-Object byte[] $Length
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
    try { $rng.GetBytes($b) } finally { $rng.Dispose() }
    return ,$b
}
function New-HexSecret { [BitConverter]::ToString((New-RandomBytes 24)).Replace('-','').ToLowerInvariant() }
function New-DemoPassword { [Convert]::ToBase64String((New-RandomBytes 8)).Replace('+','A').Replace('/','B').Substring(0,10) }
function Sql-Text {
    param([string]$Value)
    # Literal hexadecimal UTF-8: no interpolar comillas ni escapar a mano.
    if ($Value.Length -eq 0) { return "''" }
    $hex = [BitConverter]::ToString($utf8.GetBytes($Value)).Replace('-','')
    return "CONVERT(0x$hex USING utf8mb4)"
}
function Get-JsonUtf8 {
    param([string]$Path,[hashtable]$Headers = @{},[string]$Method='GET',[object]$Payload=$null)
    $argsWeb = @{Uri="$baseUrl$Path"; Headers=$Headers; Method=$Method; UseBasicParsing=$true; TimeoutSec=15}
    if ($null -ne $Payload) {
        $argsWeb.ContentType = 'application/json; charset=utf-8'
        $argsWeb.Body = $utf8.GetBytes(($Payload | ConvertTo-Json -Depth 12 -Compress))
    }
    $r = Invoke-WebRequest @argsWeb
    $json = $utf8.GetString($r.RawContentStream.ToArray()).TrimStart([char]0xFEFF)
    foreach ($item in (ConvertFrom-Json -InputObject $json)) { if ($null -ne $item) { Write-Output $item } }
}
function Protect-File {
    param([string]$Path)
    # Solo usuario actual y SYSTEM. No se imprime el contenido.
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent().User
    $system = [System.Security.Principal.SecurityIdentifier]::new('S-1-5-18')
    $acl = [System.Security.AccessControl.FileSecurity]::new()
    $acl.SetOwner($identity)
    $acl.SetAccessRuleProtection($true,$false)
    foreach ($sid in @($identity,$system)) {
        $rule = [System.Security.AccessControl.FileSystemAccessRule]::new($sid,[System.Security.AccessControl.FileSystemRights]::FullControl,[System.Security.AccessControl.AccessControlType]::Allow)
        $acl.AddAccessRule($rule)
    }
    Set-Acl -LiteralPath $Path -AclObject $acl
}

# Comprobaciones previas: nunca usar un daemon remoto ni el entorno cloud.
foreach ($cmd in @('git','docker')) { if (-not (Get-Command $cmd -ErrorAction SilentlyContinue)) { throw "Falta $cmd. Instala Git y Docker Desktop." } }
if ($env:DOCKER_HOST -or $env:DOCKER_CONTEXT) { throw 'Quita DOCKER_HOST/DOCKER_CONTEXT de esta terminal y selecciona Docker Desktop local.' }
$endpoint = & docker context inspect --format '{{.Endpoints.docker.Host}}'
if ($LASTEXITCODE -ne 0 -or "$endpoint" -notmatch '^npipe:') { throw 'Selecciona el contexto local de Docker Desktop en Windows (npipe).' }
$os = & docker info --format '{{.OSType}}'
if ($LASTEXITCODE -ne 0 -or "$os" -ne 'linux') { throw 'Inicia Docker Desktop con contenedores Linux.' }
Invoke-Native docker @('compose','version')
foreach ($name in @('MYSQL_ROOT_PASSWORD','DB_PASSWORD','JWT_SECRET','LOCAL_PORT','COMPOSE_FILE','COMPOSE_PROFILES','COMPOSE_ENV_FILES')) {
    if (Test-Path "Env:$name") { throw "Variable de entorno $name presente. Abre una terminal limpia para evitar sobrescrituras." }
}
if ($Proyecto -eq 'radiojugoseo-cloud') { throw 'Este instalador es solo local.' }
$catalog = @(foreach ($item in (ConvertFrom-Json -InputObject ([IO.File]::ReadAllText((Join-Path $root 'datos\programas.json'),$utf8)))) { $item })
if ($catalog.Count -ne 4 -or (@($catalog | ForEach-Object { $_.horarios }).Count -ne 19)) { throw 'Catalogo inicial no valido.' }

if ($Reanudar) {
    if (-not (Test-Path $marker)) { throw 'No existe una instalacion preparada por este script.' }
    $state = ConvertFrom-Json ([IO.File]::ReadAllText($marker,$utf8))
    if ($state.proyecto -ne $Proyecto -or [int]$state.puerto -ne $Puerto -or $state.ruta -ne $root) { throw 'Proyecto, puerto o ruta no coinciden con la instalacion original.' }
    if ($state.completado -eq $true) { throw 'La instalacion ya fue validada. Para iniciarla de nuevo usa docker compose up -d con el mismo proyecto.' }
    foreach ($path in @('sources','mysql\init','.env','.env.demo')) { if (-not (Test-Path (Join-Path $root $path))) { throw "Falta $path. No se regeneraran secretos." } }
} else {
    foreach ($path in @('sources','mysql','.env','.env.demo','.instalacion.json')) { if (Test-Path (Join-Path $root $path)) { throw "Existe $path. Usa una copia nueva o -Reanudar si esta instalacion ya fue preparada." } }
    $existing = & docker ps -aq --filter "label=com.docker.compose.project=$Proyecto"
    if ($LASTEXITCODE -ne 0 -or $existing) { throw "Ya existen contenedores del proyecto $Proyecto. Usa otro -Proyecto." }
    $volumes = & docker volume ls -q
    if ($LASTEXITCODE -ne 0 -or $volumes -contains "${Proyecto}_datos_mysql") { throw "Ya existe un volumen para $Proyecto. Usa otro -Proyecto; no lo borres." }
    $networks = & docker network ls --format '{{.Name}}'
    if ($LASTEXITCODE -ne 0 -or $networks -contains "${Proyecto}_default") { throw "Ya existe una red para $Proyecto. Usa otro -Proyecto." }
    $listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback,$Puerto)
    try { $listener.Start() } catch { throw "Puerto $Puerto ocupado. Usa otro -Puerto." } finally { $listener.Stop() }

    Write-Host '1/5 Descargando las cinco versiones validadas...' -ForegroundColor Cyan
    $stage = Join-Path $root ('.preparar-' + [Guid]::NewGuid().ToString('N'))
    $src = Join-Path $stage 'sources'
    $init = Join-Path $stage 'mysql\init'
    New-Item -ItemType Directory -Path $src,$init -Force | Out-Null
    try {
        foreach ($repo in $repos) {
            $clone = Join-Path $stage ('repo-' + $repo.Name)
            $archive = Join-Path $stage ($repo.Name + '.zip')
            $dest = Join-Path $src $repo.Name
            Invoke-Native git @('clone','--quiet','--no-checkout',"https://github.com/RadioJugoseo-Proyecto/$($repo.Repo).git",$clone)
            $actual = & git -C $clone rev-parse "$($repo.Sha)^{commit}"
            if ($LASTEXITCODE -ne 0 -or "$actual" -ne $repo.Sha) { throw "Commit no disponible: $($repo.Repo)" }
            Invoke-Native git @('-C',$clone,'archive','--format=zip',"--output=$archive",$repo.Sha)
            Expand-Archive -LiteralPath $archive -DestinationPath $dest
            if ($repo.Name -eq 'frontend') {
                Copy-Item (Join-Path $root 'docker\Frontend.Dockerfile') (Join-Path $dest 'Dockerfile')
                Copy-Item (Join-Path $root 'docker\nginx.conf') (Join-Path $dest 'nginx.conf')
            } else { Copy-Item (Join-Path $root 'docker\Java.Dockerfile') (Join-Path $dest 'Dockerfile') }
            [IO.File]::WriteAllText((Join-Path $dest '.dockerignore'),"node_modules`ndist`ntarget`ncoverage`n.git`n.env`n.env.*`n",$utf8)
            Write-Host "  VALIDADO: $($repo.Name) $($repo.Sha.Substring(0,7))"
        }
        Write-Host '2/5 Preparando esquemas, UTF-8 y cuentas ficticias...' -ForegroundColor Cyan
        $scripts = @(
            @('usuarios\database\schema.sql','01-usuarios.sql',''),
            @('programas\database\schema.sql','02-programas.sql',''),
            @('programas\database\migration_v2_catalogo.sql','03-programas-v2.sql',''),
            @('programas\database\migration_v3_emision_unica.sql','04-programas-v3.sql',"USE radiojugoseo_programas;`n"),
            @('tienda\database\schema.sql','05-tienda.sql','')
        )
        foreach ($s in $scripts) {
            $sql = [IO.File]::ReadAllText((Join-Path $src $s[0]),$utf8)
            [IO.File]::WriteAllText((Join-Path $init $s[1]),"SET NAMES utf8mb4;`n$($s[2])$sql",$utf8)
        }
        $rootPassword = New-HexSecret
        $dbPassword = New-HexSecret
        $jwt = [Convert]::ToBase64String((New-RandomBytes 32))
        $envStage = Join-Path $stage '.env'
        [IO.File]::WriteAllText($envStage,"MYSQL_ROOT_PASSWORD=$rootPassword`nDB_PASSWORD=$dbPassword`nJWT_SECRET=$jwt`nLOCAL_PORT=$Puerto`n",$utf8)
        Protect-File $envStage
        $grants = @"
SET NAMES utf8mb4;
CREATE USER IF NOT EXISTS 'jugoseo_app'@'%' IDENTIFIED BY '$dbPassword';
GRANT SELECT, INSERT, UPDATE, DELETE ON radiojugoseo_usuarios.* TO 'jugoseo_app'@'%';
GRANT SELECT, INSERT, UPDATE, DELETE ON radiojugoseo_programas.* TO 'jugoseo_app'@'%';
GRANT SELECT, INSERT, UPDATE, DELETE ON radiojugoseo_tienda.* TO 'jugoseo_app'@'%';
"@
        [IO.File]::WriteAllText((Join-Path $init '06-permisos.sql'),$grants,$utf8)
        $demoAccounts = @(
            @{Nombre='Cliente'; Correo='cliente@gmail.com'; Rol='Cliente'; Tipo="'Radioescucha Oficial'"},
            @{Nombre='Administrador'; Correo='admin@jugoseo.com'; Rol='Administrador'; Tipo='NULL'},
            @{Nombre='Locutor'; Correo='locutor@jugoseo.com'; Rol='Locutor'; Tipo='NULL'}
        )
        # Imagen auxiliar solo para generar BCrypt. No queda un contenedor extra.
        Invoke-Native docker @('pull','httpd:2.4-alpine')
        $seed = New-Object 'System.Collections.Generic.List[string]'
        $credentials = New-Object 'System.Collections.Generic.List[string]'
        $seed.Add('SET NAMES utf8mb4;')
        $seed.Add('START TRANSACTION;')
        foreach ($a in $demoAccounts) {
            $password = New-DemoPassword
            $hashOutput = @($password | & docker run --rm -i --network none --entrypoint htpasswd httpd:2.4-alpine -niB -C 12 demo)
            $hashExit = $LASTEXITCODE
            if ($hashExit -ne 0) { throw "htpasswd fallo (codigo $hashExit)." }
            # htpasswd puede devolver una segunda linea vacia. No convertir el arreglo a texto.
            $hashLines = @($hashOutput | ForEach-Object { ([string]$_).Trim() } | Where-Object { $_ -ne '' })
            if ($hashLines.Count -ne 1) { throw 'Respuesta inesperada de htpasswd al generar BCrypt.' }
            $hashLine = [string]$hashLines[0]
            if ($hashLine -notmatch '^demo:(\$2[aby]\$12\$[./A-Za-z0-9]{53})$') { throw 'Formato BCrypt inesperado.' }
            $hash = $Matches[1]
            $credentials.Add("$($a.Correo)=$password")
            $seed.Add("INSERT INTO radiojugoseo_usuarios.usuarios (nombre,apellido,correo,password_hash,tipo,activo,rol_id) SELECT '$($a.Nombre)','Demo','$($a.Correo)','$hash',$($a.Tipo),TRUE,id FROM radiojugoseo_usuarios.roles WHERE nombre='$($a.Rol)';")
        }
        $seed.Add("SET @locutor_id = (SELECT id FROM radiojugoseo_usuarios.usuarios WHERE correo='locutor@jugoseo.com');")
        $seed.Add('USE radiojugoseo_programas;')
        foreach ($p in $catalog) {
            $loc = if ($p.slug -in @('dando-jugo','krrete-radial')) { '@locutor_id' } else { 'NULL' }
            $fields = @((Sql-Text $p.nombre),(Sql-Text $p.descripcion),$loc,(Sql-Text $p.diaSemana),(Sql-Text $p.horaInicio),(Sql-Text $p.horaFin),'TRUE',(Sql-Text $p.slug),(Sql-Text $p.conductor),(Sql-Text $p.imagen),(Sql-Text $p.horarioDetalle),(Sql-Text (ConvertTo-Json -InputObject @($p.parrafos) -Compress)),(Sql-Text (ConvertTo-Json -InputObject @($p.caracteristicas) -Compress)))
            $seed.Add('INSERT INTO programas (nombre,descripcion,locutor_id,dia_semana,hora_inicio,hora_fin,activo,slug,conductor,imagen,horario_detalle,parrafos,caracteristicas) VALUES ('+($fields -join ',')+');')
            $seed.Add('SET @programa_id = LAST_INSERT_ID();')
            foreach ($h in $p.horarios) { $seed.Add("INSERT INTO programa_horarios (programa_id,dia_semana,hora_inicio,hora_fin) VALUES (@programa_id,'$($h.diaSemana)','$($h.horaInicio)','$($h.horaFin)');") }
        }
        $seed.Add('COMMIT;')
        [IO.File]::WriteAllLines((Join-Path $init '07-demo.sql'),$seed,$utf8)
        $demoStage = Join-Path $stage '.env.demo'
        [IO.File]::WriteAllLines($demoStage,$credentials,$utf8)
        Protect-File $demoStage
        Move-Item -LiteralPath $src -Destination (Join-Path $root 'sources')
        Move-Item -LiteralPath (Join-Path $stage 'mysql') -Destination (Join-Path $root 'mysql')
        Move-Item -LiteralPath $envStage -Destination $envFile
        Move-Item -LiteralPath $demoStage -Destination $demoFile
        [IO.File]::WriteAllText($marker,(@{proyecto=$Proyecto;puerto=$Puerto;ruta=$root;completado=$false} | ConvertTo-Json -Compress),$utf8)
    } finally {
        if (Test-Path $stage) { Remove-Item -LiteralPath $stage -Recurse -Force }
    }
}
# Resguardo adicional: no iniciar contenedores pertenecientes a otra carpeta.
$projectContainers = @(& docker ps -aq --filter "label=com.docker.compose.project=$Proyecto")
if ($LASTEXITCODE -ne 0) { throw 'No se pudo consultar el proyecto Docker.' }
foreach ($id in $projectContainers) {
    $directory = & docker inspect --format '{{index .Config.Labels "com.docker.compose.project.working_dir"}}' $id
    if ($LASTEXITCODE -ne 0 -or "$directory" -ne $root) { throw "El proyecto $Proyecto pertenece a otra carpeta." }
}
Write-Host '3/5 Compilando los cinco modulos en secuencia...' -ForegroundColor Cyan
Invoke-Compose @('config','--quiet')
foreach ($repo in $repos) {
    try { Invoke-Compose @('build',$repo.Name) } catch {
        Write-Host "Reintentando compilacion de $($repo.Name) una vez..." -ForegroundColor Yellow
        Start-Sleep -Seconds 5
        Invoke-Compose @('build',$repo.Name)
    }
}
Write-Host '4/5 Iniciando los seis contenedores...' -ForegroundColor Cyan
Invoke-Compose @('up','-d')
Write-Host '5/5 Comprobando disponibilidad y datos iniciales...' -ForegroundColor Cyan
$deadline = (Get-Date).AddMinutes(5)
$ready = $false
while ((Get-Date) -lt $deadline) {
    try {
        $null = Invoke-WebRequest -Uri $baseUrl -UseBasicParsing -TimeoutSec 5
        $products = @(Get-JsonUtf8 '/api/v1/productos')
        $programs = @(Get-JsonUtf8 '/api/v1/programas')
        $live = @(Get-JsonUtf8 '/api/v1/transmisiones?estado=EN_VIVO')
        # Una ruta protegida debe rechazar acceso sin token; confirma Usuarios disponible.
        try { $null = Invoke-WebRequest -Uri "$baseUrl/api/v1/usuarios/me" -UseBasicParsing -TimeoutSec 5; throw 'Ruta protegida sin autenticacion.' }
        catch [System.Net.WebException] { if ($null -eq $_.Exception.Response -or [int]$_.Exception.Response.StatusCode -ne 401) { throw } }
        $ready = $true; break
    } catch { Start-Sleep -Seconds 5 }
}
if (-not $ready) { Invoke-Compose @('ps'); throw 'La aplicacion no respondio dentro del plazo. Revisa docker compose logs y usa -Reanudar.' }
$secretMap = @{}
foreach ($line in [IO.File]::ReadAllLines($demoFile,$utf8)) { $pair = $line -split '=',2; $secretMap[$pair[0]] = $pair[1] }
$roles = @{'cliente@gmail.com'='Cliente';'admin@jugoseo.com'='Administrador';'locutor@jugoseo.com'='Locutor'}
$locutorId = $null
foreach ($mail in $roles.Keys) {
    $session = Get-JsonUtf8 '/api/v1/auth/login' -Method POST -Payload @{correo=$mail;password=$secretMap[$mail]}
    if ($session.rol -ne $roles[$mail] -or -not $session.token) { throw "Autenticacion incorrecta del rol $($roles[$mail])." }
    $me = Get-JsonUtf8 '/api/v1/usuarios/me' -Headers @{Authorization="Bearer $($session.token)"}
    if ($me.correo -ne $mail -or $me.rol -ne $roles[$mail]) { throw "Identidad incorrecta del rol $($roles[$mail])." }
    if ($roles[$mail] -eq 'Locutor') { $locutorId = [long]$session.id }
    Write-Host "  LOGIN OK: $($roles[$mail])" -ForegroundColor Green
}
# Verificar el contenido exacto de la instalacion inicial, incluso si se reanudo.
& {
    if ($products.Count -ne 6 -or $programs.Count -ne 4 -or $live.Count -ne 0) { throw 'Los totales iniciales no coinciden (6 productos, 4 programas, 0 emisiones activas).' }
    foreach ($p in $catalog) {
        $match = @($programs | Where-Object slug -eq $p.slug)
        if ($match.Count -ne 1) { throw "Programa ausente o duplicado: $($p.slug)" }
        $v = $match[0]
        foreach ($field in @('nombre','descripcion','conductor','imagen','horarioDetalle','activo')) { if ($v.$field -cne $p.$field) { throw "Diferencia en $($p.slug): $field" } }
        foreach ($field in @('parrafos','caracteristicas')) { if ((ConvertTo-Json -InputObject @($v.$field) -Compress) -cne (ConvertTo-Json -InputObject @($p.$field) -Compress)) { throw "Diferencia en $($p.slug): $field" } }
        $expectedLoc = if ($p.slug -in @('dando-jugo','krrete-radial')) { $locutorId } else { $null }
        if ($v.locutorId -ne $expectedLoc) { throw "Asignacion incorrecta: $($p.slug)" }
        $a = @($v.horarios | ForEach-Object { "$($_.diaSemana)|$($_.horaInicio.Substring(0,5))|$($_.horaFin.Substring(0,5))" } | Sort-Object)
        $b = @($p.horarios | ForEach-Object { "$($_.diaSemana)|$($_.horaInicio)|$($_.horaFin)" } | Sort-Object)
        if (($a -join ';') -cne ($b -join ';')) { throw "Horarios incorrectos: $($p.slug)" }
    }
    # Comprueba las seis descripciones desde el SQL fuente, no solo la cantidad.
    $sqlText = [IO.File]::ReadAllText((Join-Path $root 'sources\tienda\database\schema.sql'),$utf8)
    $rows = [regex]::Matches($sqlText,"\('([A-Z0-9]+)','[^']*','([^']*)','(?:Poleras|Tazas|Eventos)',")
    if ($rows.Count -ne 6) { throw 'No se pudo identificar el catalogo SQL original.' }
    foreach ($row in $rows) {
        $found = @($products | Where-Object codigo -eq $row.Groups[1].Value)
        if ($found.Count -ne 1 -or $found[0].descripcion -cne $row.Groups[2].Value) { throw "Descripcion incorrecta: $($row.Groups[1].Value)" }
    }
}
Invoke-Compose @('ps')
[IO.File]::WriteAllText($marker,(@{proyecto=$Proyecto;puerto=$Puerto;ruta=$root;completado=$true} | ConvertTo-Json -Compress),$utf8)
Write-Host "LISTO: $baseUrl" -ForegroundColor Green
Write-Host "Productos: $($products.Count); programas: $($programs.Count); horarios: $(@($programs | ForEach-Object {$_.horarios}).Count); emisiones activas: $($live.Count)"
Write-Host "Credenciales locales (no publicar): $demoFile"
Write-Host "Para detener sin perder datos: docker compose -p $Proyecto -f compose.yaml down"
