# RadioJugoseo — despliegue reproducible

Configuración de despliegue del proyecto académico RadioJugoseo. Seis contenedores: React/Nginx, API Gateway, Usuarios, Programas, Tienda y MySQL 8.4. Los cinco repositorios de aplicación permanecen independientes; los scripts fijan los commits validados de `main`.

## Estado

El entorno Docker local fue compilado y probado en Windows el 3 de diciembre de 2026: seis contenedores activos, catálogo de seis productos y cuatro programas con 19 horarios, tres roles, regresión funcional de 16 comprobaciones y persistencia de MySQL tras recrear los contenedores. La preparación Linux y el despliegue cloud fueron ejecutados y validados exitosamente en AWS EC2 el 3 de diciembre de 2026.

## Windows (local) — instalación automatizada

Requisitos: Windows PowerShell 5.1 o superior, Git, Docker Desktop iniciado con contenedores Linux, conexión a Internet y puerto 8090 libre. No se requiere instalar Java, Maven, Node.js ni MySQL en el host.

Desde PowerShell, en una carpeta de trabajo nueva:

```powershell
git clone https://github.com/RadioJugoseo-Proyecto/RadioJugoseo-Deploy.git
cd RadioJugoseo-Deploy
powershell.exe -ExecutionPolicy Bypass -File .\instalar.ps1
```

El instalador descarga las cinco versiones fijadas, genera secretos nuevos, prepara los esquemas SQL con UTF-8 y datos ficticios, compila los módulos secuencialmente, inicia seis contenedores y verifica las APIs, los tres roles, el catálogo y los horarios. No modifica instalaciones existentes ni recursos AWS.

Cuando aparezca `LISTO: http://localhost:8090`, abrir esa dirección en el navegador. Para consultar las tres credenciales generadas, desde la carpeta del repositorio ejecutar:

```powershell
notepad.exe (Join-Path (Get-Location).Path '.env.demo')
```

Las contraseñas son exclusivas de cada instalación y no deben publicarse. Se inicializan seis productos, cuatro programas, 19 horarios y tres cuentas (Cliente, Locutor y Administrador), con dos programas asignados al locutor.

### Operación local

Desde la misma carpeta del repositorio:

```powershell
docker compose -p radiojugoseo -f compose.yaml ps
docker compose -p radiojugoseo -f compose.yaml down
docker compose -p radiojugoseo -f compose.yaml up -d
```

`down` conserva el volumen MySQL. No utilizar `down -v` si se desea conservar los datos. No ejecutar de nuevo el instalador para iniciar una instalación ya completada. Si una instalación preparada falla antes de terminar, puede reanudarse con `powershell.exe -ExecutionPolicy Bypass -File .\instalar.ps1 -Reanudar`, conservando el mismo proyecto, puerto y carpeta. Consultar `docker compose -p radiojugoseo -f compose.yaml logs --tail=100` para diagnosticar errores. Para una prueba aislada pueden especificarse `-Proyecto` y `-Puerto`; utilizar esos mismos valores al reanudar y el nombre de proyecto correspondiente en los comandos de Compose.

El flujo definitivo sin parámetros se validó el 3 de diciembre de 2026 en Windows con Docker Compose 2.2.3, desde una copia nueva, con fuentes, secretos y volumen MySQL nuevos, aprovechando la caché de imágenes y dependencias de Docker del equipo. La instalación depende de la disponibilidad de Internet, Docker y los repositorios e imágenes externos.


## Linux / EC2 (validado)

Requisitos: Git, OpenSSL, Docker Engine con Compose y Buildx. En una instalación nueva ejecutar `bash preparar-linux.sh`. Genera fuentes y secretos exclusivos del servidor. No crea recursos AWS ni activa la publicación pública.

Antes de construir para la nube, definir `PUBLIC_ORIGIN=https://<ip-publica-o-dominio>` en `.env` (sin barra final; sustituir el marcador por la URL real). Configurar un proxy HTTPS en el host, con certificado válido y destino `http://127.0.0.1:8090`. El puerto 8090 permanece ligado a loopback, los servicios internos no publican puertos. No publicar credenciales de demostración conocidas. Restringir SSH y verificar HTTPS antes de crear cuentas y exponer autenticación.

```bash
docker compose -p radiojugoseo-cloud -f compose.yaml -f compose.cloud.yaml config --quiet
docker compose -p radiojugoseo-cloud -f compose.yaml -f compose.cloud.yaml build usuarios
docker compose -p radiojugoseo-cloud -f compose.yaml -f compose.cloud.yaml build programas
docker compose -p radiojugoseo-cloud -f compose.yaml -f compose.cloud.yaml build tienda
docker compose -p radiojugoseo-cloud -f compose.yaml -f compose.cloud.yaml build gateway
docker compose -p radiojugoseo-cloud -f compose.yaml -f compose.cloud.yaml build frontend
docker compose -p radiojugoseo-cloud -f compose.yaml -f compose.cloud.yaml up -d
```

Si cambia la URL pública, modificar `PUBLIC_ORIGIN` y reconstruir el frontend. No exponer el sistema mediante HTTP público sin protección de transporte. El proxy TLS fue configurado mediante un contenedor Nginx independiente, utilizando un certificado de dirección IP emitido por Let's Encrypt. Esta configuración se realizó manualmente en el servidor.

## Seguridad y datos iniciales

Los archivos `.env`, `.env.demo`, `.instalacion.json`, `sources/` y `mysql/` son generados e ignorados por Git. No publicar sus contenidos ni las salidas de `docker compose config` que incluyan secretos. El instalador local genera automáticamente roles, productos, cuentas y programas de demostración. En la preparación Linux/EC2 las cuentas y programas se inicializan por separado con datos ficticios y contraseñas nuevas. No importar datos personales de la instalación anterior. No eliminar volúmenes para resolver fallas.

## Resultados del despliegue AWS

| Componente | Configuración validada |
|---|---|
| Proveedor | Amazon Web Services |
| Servicio | EC2 |
| Región | us-east-1 |
| Instancia | t3.medium |
| Sistema operativo | Amazon Linux 2023 |
| Procesadores | 2 vCPU |
| Memoria | 4 GiB nominales |
| Almacenamiento | 30 GiB gp3 |
| Docker Engine (CLI) | 25.0.14 |
| Docker Compose | 2.32.4 |
| Base de datos | MySQL 8.4 |
| Proxy HTTPS | Nginx |
| Certificado TLS | Let's Encrypt |
| Dirección pública | Elastic IP |
| Contenedores operativos | 7 |

### Arquitectura de despliegue

```mermaid
flowchart TD
    A[Navegador] -->|HTTPS 443| B[Proxy Nginx]
    B -->|HTTP local 8090| C[Frontend React y Nginx]
    C -->|REST /api| D[API Gateway]
    D --> E[Usuarios y roles]
    D --> F[Programas y transmisiones]
    D --> G[Tienda]
    subgraph DB[Contenedor MySQL 8.4]
        H[(Esquema usuarios)]
        I[(Esquema programas)]
        J[(Esquema tienda)]
    end
    E --> H
    F --> I
    G --> J
    DB --- K[Volumen persistente]
```

Los tres esquemas MySQL se alojan en un único contenedor de base de datos con volumen persistente. Los puertos internos de los microservicios y MySQL no se publican en Internet.

### Validación

- Compilación exitosa de las cinco imágenes de aplicación.
- Inicialización exitosa de MySQL.
- Respuestas HTTP 200 del frontend y las APIs públicas mediante HTTPS.
- Tres cuentas de demostración correspondientes a los roles del sistema.
- Seis productos, cuatro programas y 19 horarios.
- Regresión funcional en AWS: 18 de 18 comprobaciones aprobadas.
- Detención y arranque de EC2 con recuperación automática de los siete contenedores.
- Conservación de la IP elástica y de los datos persistentes.

### Consumo de recursos observado

Durante la validación de los seis contenedores base:

- Memoria total de los contenedores: aproximadamente 1,58 GiB.
- Memoria disponible en el servidor: 1,5 GiB.
- Almacenamiento disponible: aproximadamente 25 GB.

Estas mediciones corresponden al funcionamiento de demostración, no a pruebas de carga.

### Consideraciones operativas

- La disponibilidad depende de las sesiones y del presupuesto de AWS Academy. Al finalizar una sesión, el laboratorio detiene EC2 y conserva los recursos dentro de los límites institucionales.
- La IP elástica permite mantener la dirección pública al reiniciar la instancia mientras siga asociada.
- Docker y los contenedores se recuperaron automáticamente en la prueba de arranque de EC2.
- El certificado utilizado en la demostración vence el 10 de diciembre de 2026.
- La renovación automática del certificado no está configurada.
- El proxy HTTPS requiere configuración manual adicional a los scripts de este repositorio.
- Se corrigió la codificación de cuatro descripciones de productos en la base desplegada. Los scripts de preparación incorporan ahora una configuración explícita UTF-8; el instalador local verificó las seis descripciones originales y el contenido de los cuatro programas en una base nueva.

## Repositorios de aplicación

- [Usuarios](https://github.com/RadioJugoseo-Proyecto/microservicio-usuarios)
- [Programas](https://github.com/RadioJugoseo-Proyecto/MicroServicio-Programas)
- [Tienda](https://github.com/RadioJugoseo-Proyecto/microservicio-tienda)
- [Gateway](https://github.com/RadioJugoseo-Proyecto/RadioJugoseo-API-Gateway)
- [Frontend](https://github.com/RadioJugoseo-Proyecto/RadioJugoseo-Frontend)
