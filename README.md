# RadioJugoseo — despliegue reproducible

Configuración de despliegue del proyecto académico RadioJugoseo. Seis contenedores: React/Nginx, API Gateway, Usuarios, Programas, Tienda y MySQL 8.4. Los cinco repositorios de aplicación permanecen independientes; los scripts fijan los commits validados de `main`.

## Estado

El entorno Docker local fue compilado y probado en Windows el 3 de diciembre de 2026: seis contenedores activos, catálogo de seis productos y cuatro programas con 19 horarios, tres roles, regresión funcional de 16 comprobaciones y persistencia de MySQL tras recrear los contenedores. La preparación Linux y la configuración cloud son propuestas aún no ejecutadas en EC2.

## Windows (local)

Requisitos: Docker Desktop con motor activo, Git, los cinco repositorios locales en Downloads y PowerShell. En una copia nueva de este repositorio, ejecutar:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\preparar.ps1
docker compose -p radiojugoseo-local config --quiet
docker compose -p radiojugoseo-local up -d --build
```

Abrir http://localhost:8090. El script rechaza sobrescribir un entorno preparado. Comprobar previamente que no exista otro proyecto/volumen con el mismo nombre; no regenerar secretos para un volumen existente. MySQL inicia los esquemas solo en un volumen nuevo. Para detener, `docker compose -p radiojugoseo-local down` sin `-v`.

## Linux / EC2 (pendiente de validación)

Requisitos: Git, OpenSSL, Docker Engine con Compose y Buildx. En una instalación nueva ejecutar `bash preparar-linux.sh`. Genera fuentes y secretos exclusivos del servidor. No crea recursos AWS ni activa la publicación pública.

Antes de construir para la nube, definir `PUBLIC_ORIGIN=https://<dominio-real>` en `.env` (sin barra final; sustituir el marcador por la URL real). Configurar un proxy HTTPS en el host, con certificado válido y destino `http://127.0.0.1:8090`. El puerto 8090 permanece ligado a loopback, los servicios internos no publican puertos. No publicar credenciales de demostración conocidas. Restringir SSH y verificar HTTPS antes de crear cuentas y exponer autenticación.

```bash
docker compose -p radiojugoseo-cloud -f compose.yaml -f compose.cloud.yaml config --quiet
docker compose -p radiojugoseo-cloud -f compose.yaml -f compose.cloud.yaml build usuarios
docker compose -p radiojugoseo-cloud -f compose.yaml -f compose.cloud.yaml build programas
docker compose -p radiojugoseo-cloud -f compose.yaml -f compose.cloud.yaml build tienda
docker compose -p radiojugoseo-cloud -f compose.yaml -f compose.cloud.yaml build gateway
docker compose -p radiojugoseo-cloud -f compose.yaml -f compose.cloud.yaml build frontend
docker compose -p radiojugoseo-cloud -f compose.yaml -f compose.cloud.yaml up -d
```

Si cambia la URL pública, modificar `PUBLIC_ORIGIN` y reconstruir el frontend. No exponer el sistema mediante HTTP público sin protección de transporte. El proxy TLS y la URL definitiva se configurarán según las posibilidades de la cuenta AWS del instituto.

## Seguridad y datos iniciales

Los archivos `.env`, `sources/` y `mysql/` son generados e ignorados por Git. No publicar sus contenidos ni las salidas de `docker compose config` que incluyan secretos. La base nueva contiene roles y productos; las cuentas y los programas se inicializan por separado con datos ficticios y contraseñas nuevas. No importar datos personales de la instalación anterior. No eliminar volúmenes para resolver fallas.

## Repositorios de aplicación

- [Usuarios](https://github.com/RadioJugoseo-Proyecto/microservicio-usuarios)
- [Programas](https://github.com/RadioJugoseo-Proyecto/MicroServicio-Programas)
- [Tienda](https://github.com/RadioJugoseo-Proyecto/microservicio-tienda)
- [Gateway](https://github.com/RadioJugoseo-Proyecto/RadioJugoseo-API-Gateway)
- [Frontend](https://github.com/RadioJugoseo-Proyecto/RadioJugoseo-Frontend)
