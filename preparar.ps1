$ErrorActionPreference = 'Stop'
$base = "$env:USERPROFILE\Downloads"
$deploy = $PSScriptRoot
$sources = Join-Path $deploy 'sources'
$init = Join-Path $deploy 'mysql\init'
$envPath = Join-Path $deploy '.env'
$utf8 = New-Object System.Text.UTF8Encoding($false)

$repos = @(
    @{Folder='RadioJugoseo-Backend'; Name='usuarios'; Sha='35988acf3feca3b84cb29bd7c41843277c8a06b5'},
    @{Folder='MicroServicio-Programas'; Name='programas'; Sha='1166bf0ffda924116877df34953af7fe831d2911'},
    @{Folder='microservicio-tienda'; Name='tienda'; Sha='c90376086ef067070205d86d682a15317fdd0481'},
    @{Folder='api-gateway'; Name='gateway'; Sha='ed567ef2d0985ad7fdaff5749fb019b8ba23c920'},
    @{Folder='RadioJugoseo-Frontend'; Name='frontend'; Sha='b05f775f93c484d896f1452d16035e3f07411ad1'}
)

if ((Test-Path $sources) -or (Test-Path $init) -or (Test-Path $envPath)) {
    throw 'Ya existe un entorno preparado o parcial. No se sobrescribiran fuentes ni credenciales.'
}
foreach ($repo in $repos) {
    $ruta = Join-Path $base $repo.Folder
    if (-not (Test-Path (Join-Path $ruta '.git'))) { throw "No se encontro $ruta" }
    $sha = git -C $ruta rev-parse main
    if ($LASTEXITCODE -ne 0 -or $sha -ne $repo.Sha) { throw "main no coincide con el commit validado de $($repo.Folder)" }
    $changes = git -C $ruta status --porcelain --untracked-files=no
    if ($LASTEXITCODE -ne 0 -or $changes) { throw "Cambios rastreados pendientes en $($repo.Folder)" }
    Write-Host "VALIDADO: $($repo.Folder) $($repo.Sha.Substring(0,7))"
}

New-Item -ItemType Directory -Path $sources, $init | Out-Null
foreach ($repo in $repos) {
    $ruta = Join-Path $base $repo.Folder
    $dest = Join-Path $sources $repo.Name
    $archive = Join-Path $deploy ("source-" + $repo.Name + '.zip')
    if (Test-Path $archive) { throw "Archivo temporal existente: $archive" }
    git -C $ruta archive --format=zip "--output=$archive" $repo.Sha
    if ($LASTEXITCODE -ne 0) { throw "Fallo git archive: $($repo.Folder)" }
    Expand-Archive -LiteralPath $archive -DestinationPath $dest
    Remove-Item -LiteralPath $archive
    if ($repo.Name -eq 'frontend') {
        Copy-Item (Join-Path $deploy 'docker\Frontend.Dockerfile') (Join-Path $dest 'Dockerfile')
        Copy-Item (Join-Path $deploy 'docker\nginx.conf') (Join-Path $dest 'nginx.conf')
    } else {
        Copy-Item (Join-Path $deploy 'docker\Java.Dockerfile') (Join-Path $dest 'Dockerfile')
    }
    [IO.File]::WriteAllText((Join-Path $dest '.dockerignore'), "node_modules`ndist`ntarget`ncoverage`n.git`n.env`n.env.*`n", $utf8)
    Write-Host "COPIA AISLADA: $($repo.Name)"
}

Copy-Item (Join-Path $sources 'usuarios\database\schema.sql') (Join-Path $init '01-usuarios.sql')
Copy-Item (Join-Path $sources 'programas\database\schema.sql') (Join-Path $init '02-programas.sql')
Copy-Item (Join-Path $sources 'programas\database\migration_v2_catalogo.sql') (Join-Path $init '03-programas-v2.sql')
$programasV3 = [IO.File]::ReadAllText((Join-Path $sources 'programas\database\migration_v3_emision_unica.sql'))
[IO.File]::WriteAllText((Join-Path $init '04-programas-v3.sql'), "USE radiojugoseo_programas;`n$programasV3", $utf8)
Copy-Item (Join-Path $sources 'tienda\database\schema.sql') (Join-Path $init '05-tienda.sql')

function New-SecretBytes {
    param([int]$Length)
    $b = New-Object byte[] $Length
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
    try { $rng.GetBytes($b) } finally { $rng.Dispose() }
    return ,$b
}
$rootPassword = [BitConverter]::ToString((New-SecretBytes 24)).Replace('-','').ToLowerInvariant()
$dbPassword = [BitConverter]::ToString((New-SecretBytes 24)).Replace('-','').ToLowerInvariant()
$jwt = [Convert]::ToBase64String((New-SecretBytes 32))
[IO.File]::WriteAllText($envPath, "MYSQL_ROOT_PASSWORD=$rootPassword`nDB_PASSWORD=$dbPassword`nJWT_SECRET=$jwt`n", $utf8)
$sql = @"
CREATE USER IF NOT EXISTS 'jugoseo_app'@'%' IDENTIFIED BY '$dbPassword';
GRANT SELECT, INSERT, UPDATE, DELETE ON radiojugoseo_usuarios.* TO 'jugoseo_app'@'%';
GRANT SELECT, INSERT, UPDATE, DELETE ON radiojugoseo_programas.* TO 'jugoseo_app'@'%';
GRANT SELECT, INSERT, UPDATE, DELETE ON radiojugoseo_tienda.* TO 'jugoseo_app'@'%';
"@
[IO.File]::WriteAllText((Join-Path $init '06-permisos.sql'), $sql, $utf8)
foreach ($file in Get-ChildItem -LiteralPath $init -Filter '*.sql') {
    $sqlText = [IO.File]::ReadAllText($file.FullName)
    [IO.File]::WriteAllText($file.FullName, "SET NAMES utf8mb4;`n$sqlText", $utf8)
}
Write-Host 'LISTO: seis scripts SQL, cinco copias de codigo y credenciales nuevas (no impresas).' -ForegroundColor Green
Write-Host 'No se modificaron los repositorios originales ni las bases existentes.'
