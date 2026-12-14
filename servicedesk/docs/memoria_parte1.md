# Ingeniería de Servicios – Práctica individual
# Parte 1: Diseño y despliegue de la plataforma de servicios *ServiceDesk*

**Alumno/a:** [NOMBRE] – UO284416  
**Máquina virtual:** 156.35.165.22  
**Curso:** 2026/2027

> Los fragmentos marcados con **[CAPTURA]** o **[RELLENAR]** se completan con los resultados reales de la VM.

---

## 1. Descripción del problema

Una empresa necesita un servicio de gestión de incidencias, **ServiceDesk**, que permita a los usuarios consultar, crear, modificar y eliminar incidencias y añadirles comentarios. El servicio se despliega en un único servidor Linux (la máquina virtual asignada) y tiene que cumplir estos requisitos:

- Separación en capas: presentación (web), lógica (API REST) y persistencia (base de datos relacional).
- Un único punto de entrada desde el exterior (reverse proxy) con tráfico cifrado (HTTPS).
- Los componentes internos (API, base de datos) no deben quedar expuestos a Internet.
- La aplicación se ejecuta como servicio del sistema, arranca sola y se recupera de fallos.
- Seguridad básica y logs suficientes para diagnosticar problemas.

## 2. Características de la máquina

| Recurso | Valor |
|---|---|
| Sistema operativo | Ubuntu 26.04.1 LTS |
| Kernel | Linux 7.0.0-15-generic (x86_64) |
| CPU | 2 núcleos virtuales |
| Memoria | 1,6 GiB de RAM + 1,2 GiB de swap |
| Disco | 18 GB (LVM, `/dev/mapper/ubuntu--vg-ubuntu--lv`), 28 % ocupado al inicio |
| IP | 156.35.165.22 |
| Hostname | `IS-mv-uo284416` (asignado con la máquina; se mantiene) |

(Todos estos datos se recogen automáticamente en `sistema/maquina.txt` del zip de entrega.)

## 3. Arquitectura

```mermaid
flowchart TB
    C[Cliente / Navegador] -- "HTTPS :443 (HTTP :80 → 301)" --> N[Nginx<br/>reverse proxy + TLS]
    N -- "ficheros estáticos" --> W[Interfaz web<br/>/var/www/servicedesk]
    N -- "HTTP 127.0.0.1:8000<br/>/api, /health, /docs" --> A[API REST<br/>FastAPI + Uvicorn<br/>usuario: servicedesk]
    A -- "SQL 127.0.0.1:5432<br/>usuario BD: servicedesk" --> P[(PostgreSQL<br/>BD: servicedesk)]
    W -. "fetch() /api/... desde el navegador" .-> N
```

Es una arquitectura **multicapa** en la que cada capa solo se comunica con la siguiente:

1. **Presentación:** página HTML+JavaScript servida por Nginx. El JavaScript se ejecuta en el navegador y hace llamadas `fetch()` a `/api/...`. **No accede nunca a la base de datos.**
2. **Proxy / entrada:** Nginx es el único proceso que escucha en la IP pública (puertos 80 y 443). Termina TLS y reenvía cada ruta al servicio interno que le corresponde.
3. **Lógica:** API REST en Python (FastAPI) que escucha **solo en 127.0.0.1:8000**.
4. **Persistencia:** PostgreSQL, que escucha **solo en localhost:5432**.

### 3.1 Diagrama de componentes

```mermaid
flowchart LR
  subgraph VM["VM 156.35.165.22 (IS-mv-uo284416)"]
    subgraph Público["Expuesto (ufw: 22, 80, 443)"]
      SSH[sshd :22]
      NGX[nginx :80/:443]
    end
    subgraph Local["Solo 127.0.0.1"]
      API[servicedesk-api :8000]
      PG[(postgresql :5432)]
    end
    NGX --> API --> PG
    SYS[systemd] -. gestiona .-> NGX & API & PG
  end
```

### 3.2 Diagrama de comunicaciones (crear una incidencia)

```mermaid
sequenceDiagram
    participant B as Navegador
    participant N as Nginx (443)
    participant A as API (127.0.0.1:8000)
    participant D as PostgreSQL (127.0.0.1:5432)
    B->>N: GET / (TLS)
    N-->>B: index.html
    B->>N: POST /api/incidents {title, description, priority}
    N->>A: POST /api/incidents (HTTP, cabeceras X-Forwarded-*)
    A->>D: INSERT INTO incidents ... RETURNING *
    D-->>A: fila creada
    A-->>N: 201 Created + JSON
    N-->>B: 201 Created + JSON
```

### 3.3 Puertos

| Puerto | Servicio | Escucha en | Expuesto | Motivo |
|---|---|---|---|---|
| 22/tcp | SSH | 0.0.0.0 | Sí | Administración remota (único acceso que da la infraestructura) |
| 80/tcp | Nginx | 0.0.0.0 | Sí | Solo redirige a HTTPS (301) |
| 443/tcp | Nginx | 0.0.0.0 | Sí | Acceso al servicio (web, API, Grafana) |
| 8000/tcp | API | 127.0.0.1 | **No** | Solo Nginx la usa |
| 5432/tcp | PostgreSQL | 127.0.0.1 | **No** | Solo la API la usa |
| 3000, 9090, 9093, 9095, 9100 | Monitorización (Parte 2) | 127.0.0.1 | **No** | Se accede a través de Nginx |

**[CAPTURA]** salida de `sudo ss -tlnp` y `sudo ufw status verbose`.

## 4. Tecnologías utilizadas

| Componente | Tecnología | Justificación |
|---|---|---|
| SO | Ubuntu/Debian | Viene con la VM; paquetes oficiales de todo lo necesario |
| Base de datos | PostgreSQL | SGBD relacional robusto, el propuesto en el enunciado |
| API | Python 3 + FastAPI + Uvicorn | Valida los datos con tipos (Pydantic) y genera **Swagger/OpenAPI automáticamente** |
| Driver BD | psycopg 3 | Driver oficial de PostgreSQL para Python, con consultas parametrizadas (sin riesgo de inyección SQL) |
| Web | HTML + JavaScript (fetch) | Sin frameworks ni compilación; Nginx la sirve como fichero estático |
| Proxy | Nginx | Reverse proxy y terminación TLS, ligero y estándar |
| TLS | OpenSSL (certificado autofirmado) | La VM no tiene dominio público, así que Let's Encrypt no es viable |
| Servicios | systemd | Arranque automático, reinicio ante fallos y logs en journald |
| Firewall | ufw (iptables/nftables) | Política por defecto de denegar y abrir solo 22/80/443 |
| Instalación | `install.sh` (bash) | Despliegue reproducible e idempotente |

## 5. Configuración de los servicios

Todo el despliegue se automatiza con `install.sh`. Pasos:

1. **Preparación de la máquina (Fase 1):** `apt update && apt upgrade`, instalación de paquetes, comprobación del hostname asignado (`IS-mv-uo284416`, ya correcto e identificativo), creación del usuario de sistema `servicedesk` (sin shell ni contraseña) y firewall.
2. **Base de datos:** creación del rol y de la base de datos, carga del esquema.
3. **API:** copia del código a `/opt/servicedesk/app`, entorno virtual en `/opt/servicedesk/venv` y fichero de entorno `/etc/servicedesk/servicedesk.env` (permisos `640 root:servicedesk`) con la cadena de conexión.
4. **Web, certificado, Nginx y systemd.**

El usuario `servicedesk` **no es propietario** del código (`root:root`, sin permisos de escritura), así que si alguien comprometiera la aplicación no podría modificar su propio código.

## 6. Diseño de la base de datos

```mermaid
erDiagram
    USERS ||--o{ COMMENTS : escribe
    INCIDENTS ||--o{ COMMENTS : tiene
    USERS {
        serial id PK
        varchar name
        varchar email UK
    }
    INCIDENTS {
        serial id PK
        varchar title
        text description
        varchar priority "low|medium|high|critical"
        varchar status "open|in_progress|resolved|closed"
        timestamptz created_at
        timestamptz updated_at
    }
    COMMENTS {
        serial id PK
        int incident_id FK
        int user_id FK
        text comment
        timestamptz created_at
    }
```

Decisiones de diseño:
- `priority` y `status` se restringen con `CHECK`, así la base de datos rechaza valores no válidos aunque la API fallara.
- `comments.incident_id` usa `ON DELETE CASCADE`: al borrar una incidencia se borran sus comentarios.
- `comments.user_id` usa `ON DELETE RESTRICT`: no se puede borrar un usuario que tiene comentarios.
- `users.email` es `UNIQUE`.
- Índices en `incidents(status)` (filtro por estado) y `comments(incident_id)` (consulta de comentarios).
- Las fechas son `TIMESTAMPTZ` y se rellenan solas (`DEFAULT now()`). La API actualiza `updated_at` en cada modificación.

**Usuarios de la base de datos:** la aplicación se conecta con el rol `servicedesk` (`NOSUPERUSER NOCREATEDB NOCREATEROLE`), propietario solo de la BD `servicedesk`. El administrador `postgres` se usa únicamente por *peer authentication* local, para las tareas de administración (backup). A `PUBLIC` se le revoca el permiso `CONNECT` sobre la BD.

Script: `app/schema.sql`. **[CAPTURA]** `sudo -u postgres psql -d servicedesk -c '\d incidents'`.

## 7. API REST y su documentación

La documentación interactiva (Swagger UI) se genera automáticamente a partir del código: **https://156.35.165.22/docs** (y en formato OpenAPI JSON en `/openapi.json`). Recoge endpoints, métodos, parámetros, esquemas de petición y respuesta, códigos HTTP y ejemplos, y permite probar cada endpoint con “Try it out”.

| Método | Endpoint | Descripción | Respuestas |
|---|---|---|---|
| GET | `/api/incidents?status_filter=&priority=` | Lista incidencias (filtros opcionales) | 200 |
| GET | `/api/incidents/{id}` | Consulta una incidencia | 200, 404 |
| POST | `/api/incidents` | Crea una incidencia | 201, 422 |
| PUT | `/api/incidents/{id}` | Modifica una incidencia (solo los campos enviados) | 200, 404, 422 |
| DELETE | `/api/incidents/{id}` | Elimina una incidencia | 204, 404 |
| GET | `/api/incidents/{id}/comments` | Comentarios de una incidencia | 200, 404 |
| POST | `/api/incidents/{id}/comments` | Añade un comentario | 201, 404, 422 |
| GET/POST | `/api/users` | Lista o crea usuarios | 200 / 201, 409 |
| GET | `/health` | Estado de la API y de la BD | 200, 503 |

Si la base de datos no está disponible, la API responde **503**; si falla una consulta, **500**.

**Formato de petición (POST /api/incidents):**
```json
{ "title": "No funciona la VPN", "description": "Desde casa", "priority": "high", "status": "open" }
```
**Respuesta (201):**
```json
{ "id": 7, "title": "No funciona la VPN", "description": "Desde casa", "priority": "high",
  "status": "open", "created_at": "2026-12-14T10:00:00Z", "updated_at": "2026-12-14T10:00:00Z" }
```

**Ejemplos con curl** (`-k` porque el certificado es autofirmado):
```bash
IP=156.35.165.22
curl -k https://$IP/api/incidents
curl -k https://$IP/api/incidents/1
curl -k -X POST https://$IP/api/incidents -H 'Content-Type: application/json' \
     -d '{"title":"Pantalla rota","priority":"high"}'
curl -k -X PUT https://$IP/api/incidents/1 -H 'Content-Type: application/json' -d '{"status":"resolved"}'
curl -k -X DELETE https://$IP/api/incidents/1 -i
curl -k https://$IP/api/incidents/2/comments
curl -k -X POST https://$IP/api/incidents/2/comments -H 'Content-Type: application/json' \
     -d '{"user_id":1,"comment":"Revisado"}'
```
**[CAPTURA]** Swagger UI y salida de los curl.

## 8. Interfaz web

`web/index.html` es una página con JavaScript que **solo** llama a la API REST (`fetch('/api/...')`). Permite listar y filtrar incidencias, crearlas, ver el detalle, cambiar estado y prioridad, eliminarlas y añadir comentarios. En la cabecera muestra el estado del servicio, que consulta `/health` cada 10 s.

Como la web y la API se sirven desde el mismo origen (`https://IP`), no hace falta configurar CORS y el navegador no habla nunca con el puerto 8000.

**[CAPTURA]** listado, detalle con comentarios y creación de una incidencia.

## 9. Nginx como reverse proxy

**Qué es un reverse proxy:** un servidor intermedio que recibe las peticiones de los clientes en nombre de uno o varios servicios internos y se las reenvía. El cliente solo ve el proxy.

**Por qué se utiliza:**
- **Punto de entrada único:** un solo puerto público (443) para la web, la API y la monitorización.
- **Seguridad:** la API y la BD no se exponen; el proxy oculta la topología interna, limita el tamaño de las peticiones (`client_max_body_size`) y añade cabeceras de seguridad.
- **Terminación TLS:** el cifrado se gestiona en un único lugar y la API no tiene que saber nada de certificados.
- **Servir estáticos** de forma eficiente sin pasar por Python.
- Permite en el futuro balancear carga entre varias instancias de la API (bloque `upstream`), cachear o limitar peticiones.

Configuración: `config/nginx/servicedesk.conf` (en la VM: `/etc/nginx/sites-available/servicedesk`).

| Ruta externa | Destino interno |
|---|---|
| `/` | Ficheros estáticos de `/var/www/servicedesk` |
| `/api/`, `/health`, `/docs`, `/openapi.json` | `http://127.0.0.1:8000` |
| `/metrics` | **403**: no se expone, solo lo consulta Prometheus en local |
| `/grafana/` | `http://127.0.0.1:3000` (login de Grafana) |
| `/prometheus/`, `/alertmanager/`, `/entrega/` | Servicios locales protegidos con usuario y contraseña (HTTP Basic sobre TLS) |

**Servicios expuestos externamente:** SSH (22) y Nginx (80→443).  
**Servicios accesibles solo desde la máquina local:** API (8000), PostgreSQL (5432), Grafana (3000), Prometheus (9090), Alertmanager (9093), notifier (9095) y Node Exporter (9100).

## 10. HTTPS

- Se genera un **certificado X.509 autofirmado** (RSA 2048, SHA-256, 825 días) con `openssl req -x509`, que incluye la IP de la VM en *Subject Alternative Name* (los navegadores modernos lo exigen).
- Nginx solo acepta **TLS 1.2 y 1.3**.
- El puerto 80 responde con **301** a `https://` y se envía la cabecera **HSTS** para que el navegador use siempre HTTPS.

**Papel del certificado:** contiene la clave pública del servidor y su identidad (CN/SAN = la IP). Durante el *handshake* TLS el servidor demuestra que tiene la clave privada y cliente y servidor acuerdan claves de sesión simétricas.
**Papel del cifrado TLS:** garantiza **confidencialidad** (nadie en la red puede leer el tráfico, por ejemplo la contraseña de Grafana), **integridad** (los datos no se pueden modificar en tránsito sin que se detecte) y **autenticación** del servidor.
Al ser autofirmado, ninguna CA de confianza lo avala, por eso el navegador avisa. El cifrado es igual de fuerte, pero el cliente tiene que verificar la huella manualmente. En producción con dominio se usaría **Let's Encrypt (certbot)**, que es gratuito y automático. Otras alternativas: una CA interna de la empresa o mkcert para desarrollo.

Comprobación:
```bash
curl -I http://156.35.165.22/            # 301 Moved Permanently -> https
curl -kI https://156.35.165.22/          # 200, Strict-Transport-Security
openssl s_client -connect 156.35.165.22:443 </dev/null 2>/dev/null | openssl x509 -noout -subject -dates
```
**[CAPTURA]** el candado o el aviso del navegador y los detalles del certificado.

## 11. Gestión mediante systemd

Unidad `/etc/systemd/system/servicedesk-api.service` (`config/systemd/servicedesk-api.service`):

| Aspecto | Configuración |
|---|---|
| Usuario de ejecución | `User=servicedesk`, `Group=servicedesk` (sin privilegios) |
| Directorio de trabajo | `WorkingDirectory=/opt/servicedesk/app` |
| Variables de entorno | `EnvironmentFile=/etc/servicedesk/servicedesk.env` (cadena de conexión fuera del código) |
| Dependencias | `After=network-online.target postgresql.service`, `Wants=postgresql.service` |
| Reinicio | `Restart=on-failure`, `RestartSec=3`, con límite de 5 reinicios en 60 s |
| Arranque automático | `WantedBy=multi-user.target` + `systemctl enable` |
| Endurecimiento | `NoNewPrivileges`, `ProtectSystem=strict`, `ProtectHome`, `PrivateTmp`... |

```bash
sudo systemctl start|stop|restart|status servicedesk-api
```
**[CAPTURA]** `systemctl status servicedesk-api`.

## 12. Logs

| Componente | Mecanismo | Dónde |
|---|---|---|
| Nginx | Ficheros propios (formato *combined*) | `/var/log/nginx/servicedesk_access.log`, `servicedesk_error.log` |
| API | stdout → **journald** (`SyslogIdentifier=servicedesk-api`) | `journalctl -u servicedesk-api` |
| PostgreSQL | Fichero propio + journald; se registran conexiones y consultas de más de 250 ms | `/var/log/postgresql/postgresql-*-main.log` |
| systemd | journald (arranques, paradas, reinicios) | `journalctl -u <servicio>`, `journalctl -b` |

Preguntas respondidas con los logs:
```bash
# ¿Qué peticiones ha recibido el servidor?
sudo tail -n 20 /var/log/nginx/servicedesk_access.log
# ¿Se ha producido algún error HTTP?
sudo awk '$9 >= 400' /var/log/nginx/servicedesk_access.log | tail
sudo journalctl -u servicedesk-api -p warning
# ¿Cuándo se inició la aplicación?
sudo journalctl -u servicedesk-api | grep -E 'Started|iniciada'
# ¿Cuándo se produjo un error y qué componente lo produjo?
sudo journalctl -p err --since today
sudo tail /var/log/nginx/servicedesk_error.log        # p.ej. "connect() failed ... upstream" => API caída
sudo tail /var/log/postgresql/postgresql-*-main.log
```
**[RELLENAR]** con ejemplos reales (están en `logs/` del zip de entrega). Por ejemplo:
```
2026-12-14 10:00:01 INFO [servicedesk] ServiceDesk API 1.0.0 iniciada. Base de datos: ok
2026-12-14 10:02:11 INFO [servicedesk] POST /api/incidents -> 201 (8.2 ms)
2026-12-14 10:05:40 ERROR [servicedesk] No se puede conectar con PostgreSQL: connection refused
2026-12-14 10:05:40 ERROR [servicedesk] GET /api/incidents -> 503 (2.1 ms)
```

## 13. Seguridad

| Medida | Implementación | Justificación |
|---|---|---|
| Firewall | ufw: `deny incoming` por defecto, se permiten 22, 80 y 443 | Reduce la superficie de ataque a lo imprescindible |
| App sin privilegios | Usuario `servicedesk`, sin shell; código propiedad de root | Mínimo privilegio: si alguien compromete la app no puede escalar ni modificar el código |
| Usuario específico en PostgreSQL | Rol `servicedesk` sin superusuario; `REVOKE CONNECT FROM PUBLIC` | La app solo puede tocar su propia BD |
| BD no accesible desde Internet | `listen_addresses='localhost'` + firewall | Doble barrera |
| Servicios internos en 127.0.0.1 | API y monitorización | Solo se llega a ellos a través de Nginx |
| SSH | `PermitRootLogin no`, `MaxAuthTries 4`, `X11Forwarding no`, fail2ban (bloqueo de 15 min tras 6 fallos) | Protección frente a fuerza bruta respetando el acceso que da la infraestructura (usuario y contraseña) |
| Servicios innecesarios | Se deshabilitan cups, avahi, bluetooth, etc. si existen | Menos superficie de ataque |
| HTTPS | TLS 1.2/1.3, HSTS, redirección 80→443 | Confidencialidad e integridad |
| Cabeceras HTTP | `X-Frame-Options`, `X-Content-Type-Options`, `Referrer-Policy`, `server_tokens off` | Mitigan clickjacking y sniffing y ocultan la versión |
| Secretos | Contraseñas aleatorias en `/etc/servicedesk/*.env` (640) y `/root/servicedesk-credenciales.txt` (600) | No se guardan en el código ni en el repositorio |
| systemd hardening | `ProtectSystem=strict`, `NoNewPrivileges`... | Aísla el proceso |
| Validación de entradas | Pydantic + consultas parametrizadas + `CHECK` en BD | Evita la inyección SQL y los datos inválidos |
| XSS | La web escapa todo el texto antes de insertarlo en el DOM | Un título malicioso no ejecuta JavaScript |

## 14. Pruebas realizadas

Script: `scripts/pruebas_parte1.sh` (`sudo sd-pruebas`). Genera `evidencias/pruebas_parte1_*.log`.

| Tipo | Prueba | Resultado esperado | Resultado |
|---|---|---|---|
| Funcional | Crear incidencia | 201 + id | [OK] |
| Funcional | Consultar incidencia | 200 | [OK] |
| Funcional | Modificar estado | 200, status = in_progress | [OK] |
| Funcional | Añadir comentario | 201 | [OK] |
| Funcional | Eliminar incidencia | 204, luego 404 | [OK] |
| Funcional | Datos inválidos | 422 | [OK] |
| Integración | Web servida por Nginx | 200 | [OK] |
| Integración | Lo creado vía API (a través de Nginx) existe en PostgreSQL | 1 fila | [OK] |
| Recuperación | `systemctl restart servicedesk-api` | /health 200 | [OK] |
| Recuperación | `kill -9` del proceso | systemd la relanza (`Restart=on-failure`) | [OK] |
| Recuperación | Reinicio de la VM | Todo arranca solo (`sd-reinicio`) | [OK] |
| Seguridad | Puerto 5432 desde la IP pública | cerrado | [OK] |
| Seguridad | Puerto 8000 desde la IP pública | cerrado | [OK] |
| Seguridad | `/metrics` desde fuera | 403 | [OK] |
| Seguridad | HTTP → HTTPS | 301 | [OK] |

Prueba adicional desde fuera de la VM (desde la tablet o el Mac):
```bash
nc -zv -w3 156.35.165.22 5432   # => Connection refused / timed out
nc -zv -w3 156.35.165.22 443    # => succeeded
```
**[CAPTURA]** salida de `sd-pruebas`.

## 15. Resultados

El servicio queda desplegado y accesible en https://156.35.165.22 con las cuatro capas funcionando y aisladas. Todas las pruebas funcionales, de integración, de recuperación y de seguridad se superan ([RELLENAR: X/X correctas]).

## 16. Problemas encontrados y solución adoptada

| Problema | Solución |
|---|---|
| Tras actualizar el sistema (`apt upgrade`) y reiniciar, la VM dejó de responder a ping y SSH | Se descartó la VPN y el cliente; se comunicó al profesor, que tiene acceso a la consola del servidor de virtualización. [RELLENAR: causa y solución] |
| Ubuntu 26.04 trae Python 3.14 y PostgreSQL 18, más recientes que las versiones de referencia de las librerías | Dependencias con versión mínima en lugar de fija y comprobación de la API con Python 3.14 antes de desplegar |
| FastAPI marca como obsoletos los eventos `on_event("startup"/"shutdown")` | Se usa el mecanismo `lifespan` |
| Nginx 1.28 avisa de que `listen ... http2` está obsoleto | El instalador detecta la versión y usa la directiva `http2 on;` |
| Ubuntu 26.04 usa por defecto las coreutils reescritas en Rust (uutils) | Se verificó que las opciones usadas en los scripts (`df --output`, `stat -c`, `sha256sum -c`...) funcionan igual |
| `pg_restore` ejecutado como `postgres` no puede leer `/var/backups/servicedesk` (permisos 700 de root) | El fichero se pasa por la entrada estándar |
| Nginx no arranca si el sistema no tiene IPv6 y se configura `listen [::]:443` | Solo se escucha en IPv4, que es la única dirección de la VM |
| Los navegadores ignoran el CN y rechazan certificados sin SAN | Se añade `subjectAltName=IP:...` con `-addext` |
| Grafana detrás de un subdirectorio (`/grafana/`) genera enlaces incorrectos si no se configura | `GF_SERVER_ROOT_URL` y `serve_from_sub_path=true` |
