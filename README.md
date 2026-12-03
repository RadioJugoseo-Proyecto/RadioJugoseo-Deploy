# RadioJugoseo — despliegue reproducible

Configuración de despliegue del proyecto académico RadioJugoseo. Seis contenedores: React/Nginx, API Gateway, Usuarios, Programas, Tienda y MySQL 8.4. Los cinco repositorios de aplicación permanecen independientes; los scripts fijan los commits validados de `main`.

## Estado

El entorno Docker local fue compilado y probado en Windows el 3 de diciembre de 2026: seis contenedores activos, catálogo de seis productos y cuatro programas con 19 horarios, tres roles, regresión funcional de 16 comprobaciones y persistencia de MySQL tras recrear los contenedores. La preparación Linux y el despliegue cloud fueron ejecutados y validados exitosamente en AWS EC2 el 3 de diciembre de 2026.

## Windows (local)

Requisitos: Docker Desktop con motor activo, Git, los cinco repositorios locales en Downloads y PowerShell. En una copia nueva de este repositorio, ejecutar:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\preparar.ps1
docker compose -p radiojugoseo-local config --quiet
docker compose -p radiojugoseo-local up -d --build
```

Abrir http://localhost:8090. El script rechaza sobrescribir un entorno preparado. Comprobar previamente que no exista otro proyecto/volumen con el mismo nombre; no regenerar secretos para un volumen existente. MySQL inicia los esquemas solo en un volumen nuevo. Para detener, `docker compose -p radiojugoseo-local down` sin `-v`.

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

Los archivos `.env`, `sources/` y `mysql/` son generados e ignorados por Git. No publicar sus contenidos ni las salidas de `docker compose config` que incluyan secretos. La base nueva contiene roles y productos; las cuentas y los programas se inicializan por separado con datos ficticios y contraseñas nuevas. No importar datos personales de la instalación anterior. No eliminar volúmenes para resolver fallas.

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
- Se corrigió la codificación de cuatro descripciones de productos en la base desplegada. Queda pendiente incorporar una configuración explícita UTF-8 a futuras inicializaciones.

## Repositorios de aplicación

- [Usuarios](https://github.com/RadioJugoseo-Proyecto/microservicio-usuarios)
- [Programas](https://github.com/RadioJugoseo-Proyecto/MicroServicio-Programas)
- [Tienda](https://github.com/RadioJugoseo-Proyecto/microservicio-tienda)
- [Gateway](https://github.com/RadioJugoseo-Proyecto/RadioJugoseo-API-Gateway)
- [Frontend](https://github.com/RadioJugoseo-Proyecto/RadioJugoseo-Frontend)
