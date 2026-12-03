#!/usr/bin/env bash
# Preparacion reproducible para Linux; no inicia Docker ni publica puertos.
set -euo pipefail
umask 022
cd -- "$(dirname -- "${BASH_SOURCE[0]}")"
for cmd in git openssl tar; do
  command -v "$cmd" >/dev/null || { echo "Falta $cmd" >&2; exit 1; }
done
for path in sources mysql .env; do
  if [[ -e "$path" || -L "$path" ]]; then
    echo "Existe $path. No se sobrescribiran fuentes ni secretos." >&2; exit 1
  fi
done
work=$(mktemp -d .preparar-XXXXXXXX)
trap 'rm -rf -- "$work"' EXIT
mkdir -p "$work/sources" "$work/mysql/init"
chmod 700 "$work" "$work/mysql"
org=https://github.com/RadioJugoseo-Proyecto
while read -r name repo sha; do
  git clone --quiet --no-checkout "$org/$repo.git" "$work/repo-$name"
  actual=$(git -C "$work/repo-$name" rev-parse "$sha^{commit}")
  [[ "$actual" == "$sha" ]] || exit 1
  mkdir "$work/sources/$name"
  git -C "$work/repo-$name" archive "$sha" | tar -x -C "$work/sources/$name"
  if [[ "$name" == frontend ]]; then
    cp docker/Frontend.Dockerfile "$work/sources/$name/Dockerfile"
    cp docker/nginx.conf "$work/sources/$name/nginx.conf"
  else
    cp docker/Java.Dockerfile "$work/sources/$name/Dockerfile"
  fi
  printf 'node_modules\ndist\ntarget\ncoverage\n.git\n.env\n.env.*\n' > "$work/sources/$name/.dockerignore"
  printf 'VALIDADO: %s %s\n' "$name" "$sha"
done <<'REPOS'
usuarios microservicio-usuarios 35988acf3feca3b84cb29bd7c41843277c8a06b5
programas MicroServicio-Programas 1166bf0ffda924116877df34953af7fe831d2911
tienda microservicio-tienda c90376086ef067070205d86d682a15317fdd0481
gateway RadioJugoseo-API-Gateway ed567ef2d0985ad7fdaff5749fb019b8ba23c920
frontend RadioJugoseo-Frontend b05f775f93c484d896f1452d16035e3f07411ad1
REPOS
src="$work/sources"
init="$work/mysql/init"
cp "$src/usuarios/database/schema.sql" "$init/01-usuarios.sql"
cp "$src/programas/database/schema.sql" "$init/02-programas.sql"
cp "$src/programas/database/migration_v2_catalogo.sql" "$init/03-programas-v2.sql"
{ printf 'USE radiojugoseo_programas;\n'; cat "$src/programas/database/migration_v3_emision_unica.sql"; } > "$init/04-programas-v3.sql"
cp "$src/tienda/database/schema.sql" "$init/05-tienda.sql"
root_password=$(openssl rand -hex 24)
db_password=$(openssl rand -hex 24)
jwt_secret=$(openssl rand -base64 32)
( umask 077; printf 'MYSQL_ROOT_PASSWORD=%s\nDB_PASSWORD=%s\nJWT_SECRET=%s\n' "$root_password" "$db_password" "$jwt_secret" > "$work/.env" )
cat > "$init/06-permisos.sql" <<SQL
CREATE USER IF NOT EXISTS 'jugoseo_app'@'%' IDENTIFIED BY '$db_password';
GRANT SELECT, INSERT, UPDATE, DELETE ON radiojugoseo_usuarios.* TO 'jugoseo_app'@'%';
GRANT SELECT, INSERT, UPDATE, DELETE ON radiojugoseo_programas.* TO 'jugoseo_app'@'%';
GRANT SELECT, INSERT, UPDATE, DELETE ON radiojugoseo_tienda.* TO 'jugoseo_app'@'%';
SQL
for sql_file in "$init"/*.sql; do
  { printf 'SET NAMES utf8mb4;\n'; cat "$sql_file"; } > "$sql_file.tmp"
  mv -- "$sql_file.tmp" "$sql_file"
done
chmod 644 "$init"/*.sql
# El directorio mysql queda privado en el host. El bind mount de init
# es legible dentro del contenedor para el usuario mysql.
mv -- "$work/sources" ./sources
mv -- "$work/mysql" ./mysql
mv -- "$work/.env" ./.env
printf 'LISTO: cinco fuentes fijadas, seis scripts SQL y secretos independientes.\n'
printf 'No se iniciaron contenedores. Configurar HTTPS antes de publicar.\n'
