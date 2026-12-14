# Ingeniería de Servicios – Práctica individual
# Parte 2: Operación y evolución del servicio *ServiceDesk*

**Alumno/a:** [NOMBRE] – [UOXXXXXX]  
**Máquina virtual:** 156.35.165.22

> **[RELLENAR]** / **[CAPTURA]** = completar con los resultados reales (están en los logs de `/var/log/servicedesk/evidencias/`).

---

## 1. Arquitectura final

```mermaid
flowchart TB
    C[Clientes] -- HTTPS --> N[Nginx :443]
    N --> W[Web estática]
    N --> A[API FastAPI :8000]
    A --> P[(PostgreSQL :5432)]
    N -- "/grafana/" --> G[Grafana :3000]
    N -- "/prometheus/ (auth)" --> PR
    N -- "/alertmanager/ (auth)" --> AM

    subgraph OPS["Sistema de monitorización (todo en 127.0.0.1)"]
      NE[Node Exporter :9100<br/>+ textfile backup] -- /metrics --> PR[Prometheus :9090<br/>TSDB 15 días + reglas]
      A -- "/metrics (app)" --> PR
      PR -- datasource --> G
      PR -- alertas --> AM[Alertmanager :9093]
      AM -- webhook --> NT[servicedesk-notifier :9095]
      NT --> LOG[alerts.log]
      NT -- HTTPS --> M[ntfy.sh → app móvil]
    end
    subgraph CONT["Continuidad"]
      T[systemd timer cada 6 h] --> BK[backup.sh / pg_dump] --> BD[/var/backups/servicedesk/]
      BK -- métrica último backup --> NE
    end
```

Todos los componentes se instalan con paquetes oficiales (Prometheus, Node Exporter y Alertmanager de la distribución; Grafana del repositorio oficial de Grafana Labs), funcionan como servicios systemd habilitados y escuchan **solo en localhost**. Desde fuera solo se llega a ellos a través de Nginx (HTTPS y autenticación).

## 2. Estrategia de monitorización

Se combinan cuatro mecanismos complementarios:

| Mecanismo | Qué es | En ServiceDesk |
|---|---|---|
| **Métrica** | Valor numérico medido periódicamente y guardado como serie temporal. Sirve para ver tendencias y calcular tasas y percentiles. | `servicedesk_http_requests_total`, `node_cpu_seconds_total`... en Prometheus |
| **Health check** | Comprobación puntual, en el momento, de si un componente funciona. Responde “sí o no, y por qué”. | `GET /health` → `{"status":"ok","database":"ok"}` o 503 |
| **Log** | Registro textual de eventos individuales con fecha y detalle. Sirve para diagnosticar el *porqué* de un fallo concreto. | journald (API), access/error de Nginx, log de PostgreSQL |
| **Alerta** | Regla que evalúa métricas de forma continua y **avisa a una persona** cuando se cumple una condición anómala durante un tiempo. | Reglas de Prometheus → Alertmanager → webhook/móvil |

Flujo típico de operación: una **alerta** (generada a partir de **métricas**) avisa al operador, que comprueba el **health check** y mira los **logs** para encontrar la causa.

Se sigue el enfoque de las **4 señales doradas** (Google SRE): tráfico, errores, latencia y saturación, junto con el método **USE** (utilización, saturación, errores) para los recursos.

## 3. Fase 1 – Indicadores

| Capa | Indicador | Métrica / fuente | Justificación |
|---|---|---|---|
| Infra | CPU % | `node_cpu_seconds_total` (modo idle) | Con la CPU saturada aumenta la latencia de todas las peticiones |
| Infra | Memoria % | `node_memory_MemAvailable_bytes / MemTotal` | Sin memoria entra el OOM killer y puede matar a PostgreSQL o a la API |
| Infra | Disco / % | `node_filesystem_avail_bytes` | Con el disco lleno PostgreSQL deja de escribir y se pierden datos |
| Infra | Red | `node_network_{receive,transmit}_bytes_total` | Sirve para detectar picos de tráfico o ataques |
| Infra | Carga | `node_load1/5/15` vs nº de CPUs | Indica si hay procesos esperando CPU o E/S |
| Servicio | Peticiones/s | `rate(servicedesk_http_requests_total[1m])` | Tráfico: mide la demanda |
| Servicio | Errores | Peticiones con `status=~"5.."` / total | Un error 5xx es un fallo que ve el usuario |
| Servicio | Latencia p50/p95/p99 | `servicedesk_http_request_duration_seconds` (histograma) | La media oculta los casos lentos; el p95 refleja lo que sufre el 5 % peor |
| Servicio | Disponibilidad API | `up{job="servicedesk-api"}` | Indica si la API responde a Prometheus |
| BD | Disponibilidad | `servicedesk_db_up` (la API hace `SELECT 1`) | Es la disponibilidad *vista desde la aplicación*, que es la que importa al usuario |
| Negocio | Incidencias por estado | `servicedesk_incidents{status}` | Contexto funcional del servicio |
| Continuidad | Antigüedad del último backup | `servicedesk_backup_last_success_timestamp_seconds` | Si los backups fallan, el RPO no se cumple |

## 4. Fase 2 – Monitorización del sistema

- **Node Exporter** (`prometheus-node-exporter`) en `127.0.0.1:9100`. Exporta CPU, memoria, sistemas de ficheros, disco, red y *load average*. Se activa además:
  - `--collector.systemd`: estado de las unidades de ServiceDesk.
  - `--collector.textfile`: métricas que escribe `backup.sh`.
- **Prometheus** en `127.0.0.1:9090` recoge cada 15 s (la API cada 10 s) y guarda las series **15 días** en su TSDB local (`/var/lib/prometheus/metrics2`).

Configuración: `config/prometheus/prometheus.yml` y `/etc/default/prometheus*` (argumentos).
**[CAPTURA]** Prometheus → Status → Targets, con todos los objetivos en estado UP.

## 5. Fase 3 – Monitorización de la aplicación

La API se instrumenta con la librería oficial `prometheus_client` y un *middleware* que mide todas las peticiones. Endpoint: `/metrics` (solo accesible en local; Nginx devuelve 403 desde fuera).

| Métrica | Tipo | Para qué |
|---|---|---|
| `servicedesk_http_requests_total{method,path,status}` | Counter | Número de peticiones y errores |
| `servicedesk_http_request_duration_seconds{method,path}` | Histogram | Tiempo de respuesta (percentiles) |
| `servicedesk_http_requests_in_progress` | Gauge | Concurrencia actual |
| `servicedesk_db_up` | Gauge | Estado de la BD desde la app |
| `servicedesk_db_errors_total` | Counter | Errores de acceso a la BD |
| `servicedesk_app_up`, `servicedesk_app_info{version}`, `servicedesk_app_start_time_seconds` | Gauge | Estado, versión y uptime |
| `servicedesk_incidents{status}` | Gauge | Incidencias por estado |

La etiqueta `path` usa la **plantilla de la ruta** (`/api/incidents/{incident_id}`) y no la URL real, para que no aparezca una serie temporal nueva por cada id (problema de cardinalidad).

## 6. Fase 4 – Health check

`GET /health` comprueba que la API responde y que PostgreSQL acepta consultas (`SELECT 1` con un tiempo máximo de 2 s):

```json
200 OK                      {"status":"ok","api":"ok","database":"ok","version":"1.0.0","uptime_seconds":3600.2}
503 Service Unavailable     {"status":"degraded","api":"ok","database":"error","database_error":"connection refused..."}
```
Si la API está caída, Nginx responde 502. El endpoint de métricas **no sustituye** al de salud: `/metrics` responde 200 aunque la BD esté caída (lo que cambia es el valor de `servicedesk_db_up`). `/health`, en cambio, devuelve 503, que es lo que necesita un balanceador o un script de comprobación.

## 7. Fase 5 – Dashboard de Grafana

Grafana está en https://156.35.165.22/grafana/. El datasource y el dashboard **“ServiceDesk – Operación”** se cargan automáticamente (*provisioning*) y el dashboard es la página de inicio.

| Fila | Paneles | Para qué le sirve al operador |
|---|---|---|
| **Estado general** | API OK/CAÍDA, BD OK/CAÍDA, nº de alertas activas, disponibilidad 24 h, uptime, antigüedad del último backup | **De un vistazo:** si todo está verde, el servicio está bien |
| **Aplicación** | Peticiones/s por código, % de errores 5xx (con umbral 5 %), latencia p50/p95/p99 (con umbral 1 s), peticiones por endpoint, disponibilidad API/BD en el tiempo, incidencias por estado | Detectar degradación y relacionarla con un instante |
| **Sistema** | CPU (umbral 90 %), RAM (90 %), disco / (85 % y 95 %), tráfico de red, carga | Identificar la causa (saturación de recursos) |

Las líneas y zonas de umbral coinciden con las de las alertas, así que el operador ve en la gráfica cuánto falta para que salte cada una.
**[CAPTURA]** dashboard en estado normal y durante un incidente.

## 8. Fase 6 – Umbrales

| Indicador | Umbral | Duración | Justificación |
|---|---|---|---|
| API no disponible | `up == 0` | 1 min | Con 4 recogidas fallidas seguidas se descarta un fallo puntual de red; 1 min de caída ya es inaceptable |
| BD no disponible | `db_up == 0` | 30 s | Sin BD todo el servicio da 503; hay que reaccionar rápido |
| Tasa de errores 5xx | > 5 % (con un mínimo de tráfico) | 1 min | Un 5 % ya es perceptible por los usuarios. Se exige tráfico mínimo para que 1 error entre 2 peticiones no dispare la alerta |
| Latencia p95 | > 1 s | 2 min | En condiciones normales el p95 está en milisegundos ([RELLENAR]); 1 s ya empeora mucho la experiencia |
| CPU | > 90 % | 2 min | Los picos breves son normales; si dura minutos hay saturación |
| Memoria | > 90 % | 5 min | Margen antes del OOM killer; Linux usa la RAM como caché, por eso se mide *MemAvailable* |
| Disco / | > 85 % (warning) y > 95 % (critical) | 1 min | 85 % deja margen para actuar (backups, logs); 95 % es riesgo inmediato |
| Backup | > 7 h sin copia correcta | 5 min | La política es cada 6 h, así que 1 h de margen |

## 9. Fase 7 – Sistema de alertas

Fichero: `config/prometheus/rules/servicedesk-alerts.yml`. Cada alerta tiene **nombre, descripción (annotations), condición (expr), severidad (label) y duración mínima (for)**:

| Alerta | Severidad | Condición | for |
|---|---|---|---|
| `ServiceDeskAPIDown` | critical | `up{job="servicedesk-api"} == 0` | 1m |
| `ServiceDeskDatabaseDown` | critical | `servicedesk_db_up == 0` | 30s |
| `ServiceDeskHighErrorRate` | critical | 5xx/total > 5 % | 1m |
| `HighCPUUsage` | warning | CPU > 90 % | 2m |
| `ServiceDeskHighLatency` | warning | p95 > 1 s | 2m |
| `HighMemoryUsage` | warning | RAM > 90 % | 5m |
| `DiskAlmostFull` / `DiskCritical` | warning / critical | Disco > 85 % / 95 % | 1m |
| `ServiceDeskBackupTooOld` | warning | último backup > 7 h | 5m |
| `NodeExporterDown` | warning | `up{job="node"} == 0` | 1m |

Alertmanager (`config/alertmanager/alertmanager.yml`) agrupa por `alertname`, envía las críticas antes (`group_wait 5s`), las repite cada 30 min o 1 h si siguen activas y avisa también cuando se **resuelven**. Hay reglas de **inhibición**: si la API está caída no se notifican además la latencia, los errores ni la BD, para no inundar al operador.

## 10. Fase 8 – Notificación

Prometheus → Alertmanager → **webhook** `http://127.0.0.1:9095/alert` → `servicedesk-notifier` (script en Python, `scripts/notifier.py`), que:
1. Registra cada notificación en `/var/log/servicedesk-alerts/alerts.log` (evidencia).
2. La reenvía a la **app móvil ntfy** (push en Android/iOS) mediante `https://ntfy.sh/<topic>`, con prioridad *urgent* para las críticas.

Evidencia **[RELLENAR con alerts.log real]**, por ejemplo:
```
2026-12-14T07:21:01+00:00 ALERTA FIRING name=ServiceDeskDatabaseDown severity=critical startsAt=2026-12-14T07:20:56Z summary="Base de datos PostgreSQL no disponible"
2026-12-14T07:22:01+00:00 ALERTA RESOLVED name=ServiceDeskDatabaseDown severity=critical ...
```
**[CAPTURA]** notificación en el móvil y alerta en la interfaz de Alertmanager.

## 11. Fases 9 y 10 – Pruebas de carga y análisis de rendimiento

Herramienta: **ApacheBench (`ab`)**, ejecutada en la propia VM contra `https://127.0.0.1/api/incidents` (pasando por Nginx + TLS + API + PostgreSQL), con escalones de concurrencia 1, 5, 10, 25, 50 y 100 de 2000 peticiones cada uno (`sudo sd-carga`). La carga se genera solo dentro de la VM, como exige el enunciado.

**[RELLENAR con `evidencias/carga_*.csv`]:**

| Concurrencia | req/s | Latencia media (ms) | p95 (ms) | p99 (ms) | Errores | CPU % | RAM % |
|---|---|---|---|---|---|---|---|
| 1 | | | | | | | |
| 5 | | | | | | | |
| 10 | | | | | | | |
| 25 | | | | | | | |
| 50 | | | | | | | |
| 100 | | | | | | | |

**[CAPTURA]** Grafana durante la prueba: escalones en peticiones/s, latencia y CPU.

**Análisis (completar con los datos):**
- **Punto de saturación aproximado:** el *throughput* deja de crecer a partir de ~[N] usuarios concurrentes, con un máximo de ~[X] req/s. A partir de ahí, si se añade más concurrencia solo **aumenta la latencia** (las peticiones esperan en cola), como predice la ley de Little: L = λ·W.
- **Recursos limitantes:** [RELLENAR: probablemente la **CPU**]. Uvicorn se ejecuta con 1 proceso y cada petición abre una conexión nueva a PostgreSQL (con autenticación SCRAM, que es costosa a propósito). Además, `ab` y el cifrado TLS de Nginx compiten por la misma CPU porque todo está en una sola VM.
- **Evolución de la latencia:** casi constante mientras no hay saturación; crece de forma lineal con la concurrencia una vez saturado.
- **Relación carga y recursos:** la CPU sube proporcionalmente a las req/s hasta llegar al 100 % de un núcleo, o de varios. La RAM apenas varía, así que la memoria no es el cuello de botella.
- **Mejoras posibles:** pool de conexiones a la BD (psycopg_pool), varios *workers* de Uvicorn (con métricas en modo multiproceso), caché de lecturas y escalado horizontal detrás de Nginx (`upstream` con varias instancias).

Como referencia, en un entorno de pruebas de 4 núcleos se obtuvieron ~103 req/s con c=1 (p95 12 ms) y ~178 req/s con c=10 y c=50, donde ya está saturado (p95 de 78 ms a 359 ms).

## 12. Fase 11 – Política de copias de seguridad

| Aspecto | Política |
|---|---|
| **Qué se copia** | La BD `servicedesk` completa (esquema y datos) con `pg_dump -Fc`, en formato *custom* comprimido que permite restaurar de forma selectiva. El código y la configuración están versionados en git y se reinstalan con `install.sh`. |
| **Cuándo** | Cada **6 horas** (00, 06, 12 y 18 h) con `servicedesk-backup.timer` (systemd, `Persistent=true`: si la VM estaba apagada a esa hora, se ejecuta al arrancar). También antes de cualquier cambio, a mano con `sudo sd-backup`. |
| **Dónde** | `/var/backups/servicedesk/` (root, permisos 700). Además la infraestructura hace una copia completa de la VM los domingos a las 00:00, que sirve de copia externa. En producción se añadiría una copia fuera de la máquina (rsync/rclone a otro servidor u objeto S3), siguiendo la regla 3-2-1. |
| **Cuántas** | Las últimas **28** (7 días); las más antiguas se borran automáticamente. |
| **Verificación** | (1) `pg_restore --list` debe leer el fichero y encontrar los datos de las 3 tablas; (2) se guarda un **SHA-256** que se comprueba antes de restaurar; (3) prueba real de restauración periódica (`sd-recuperacion`); (4) métrica de antigüedad del último backup con alerta. |

Scripts: `scripts/backup.sh`, `scripts/restore.sh`. **[CAPTURA]** `systemctl list-timers` y `ls -lh /var/backups/servicedesk`.

## 13. Fase 12 – Continuidad y recuperación (procedimiento paso a paso)

Ejecutado con `sudo sd-recuperacion` (log en `evidencias/recuperacion_*.log`):

1. **Crear información:** se crean 3 incidencias críticas con la API.
2. **Realizar una copia:** `backup.sh` genera `servicedesk-AAAAMMDD-HHMMSS.dump` y su `.sha256`.
3. **Simular la pérdida:** `DROP TABLE comments, incidents, users CASCADE;`. La API empieza a devolver 500.
4. **Restaurar** (`restore.sh`):
   1. comprobar el SHA-256 y el formato de la copia;
   2. parar la API (`systemctl stop servicedesk-api`) para que nadie escriba;
   3. cerrar conexiones, `DROP DATABASE` y `CREATE DATABASE servicedesk OWNER servicedesk`;
   4. `pg_restore --no-owner --role=servicedesk`;
   5. arrancar la API y esperar a que `/health` devuelva 200.
5. **Comprobar:** el nº de incidencias coincide con el de antes de la pérdida y la web vuelve a mostrarlas.

**[CAPTURA]** antes, durante (error) y después.

## 14. Fase 13 – RPO y RTO

- **RPO objetivo = 6 horas.** Con copias cada 6 h, en el peor caso se pierden los cambios de las últimas 6 h. Para un servicio interno de incidencias se considera aceptable (las incidencias perdidas se pueden volver a registrar). Si hiciera falta un RPO de minutos habría que usar *archivado WAL* (PITR) o una réplica.
- **RTO objetivo = 30 minutos** (detección + decisión + restauración + comprobación).

| | Objetivo | Conseguido |
|---|---|---|
| RPO | 6 h | 6 h (por diseño) / 0 en la prueba controlada (copia justo antes) |
| RTO | 30 min | **[RELLENAR] s** de restauración técnica (`sd-recuperacion`) + ~1 min de detección por alertas |

Conclusión: el RTO conseguido es muy inferior al objetivo porque la BD es pequeña. El tiempo de restauración crece con el tamaño de la BD, así que conviene repetir la prueba periódicamente.

## 15. Fase 14 – Simulación de incidentes

Cada incidente se ejecuta con `sudo sd-incidente N`, que mide automáticamente los tiempos y guarda la evidencia en `evidencias/incidenteN_*.log`.

### Incidente 1 – API caída
- **Fallo:** `systemctl stop servicedesk-api`.
- **Lo que ve el usuario:** la web muestra “API no disponible” y Nginx devuelve 502.
- **Detección:** Prometheus no puede leer `/metrics` (`up=0`). La alerta `ServiceDeskAPIDown` pasa a *pending* y a *firing* tras 1 min.
- **Alerta:** llega a Alertmanager, al log y al móvil.
- **Diagnóstico:** `systemctl status servicedesk-api` → *inactive (dead)*; el error log de Nginx muestra `connect() failed (111: Connection refused) while connecting to upstream`.
- **Recuperación:** `systemctl start servicedesk-api`.
- **Comprobación:** `/health` = 200 y la alerta pasa a *resolved*.
- **Tiempos:** fallo → alerta [RELLENAR] s; fallo → recuperado [RELLENAR] s.

### Incidente 2 – Base de datos parada
- **Fallo:** `systemctl stop postgresql`.
- **Usuario:** la web muestra “Servicio degradado (BD: error)”; las operaciones devuelven 503 “Base de datos no disponible”.
- **Logs:** la API registra `ERROR ... No se puede conectar con PostgreSQL: connection refused`; en el journal de postgresql aparece la parada.
- **Métricas:** `servicedesk_db_up = 0`, `up{api} = 1` (la API sigue viva) y suben las peticiones 5xx.
- **/health:** 503 `{"status":"degraded","database":"error"}`.
- **Alerta:** `ServiceDeskDatabaseDown` (critical) a los ~45 s. La alerta de tasa de errores queda inhibida.
- **Recuperación:** `systemctl start postgresql`. La API vuelve a conectar sola en la siguiente petición (no hace falta reiniciarla).
- **Tiempos:** [RELLENAR].

### Incidente 3 – Consumo elevado de CPU
- **Fallo:** `stress-ng --cpu $(nproc)`.
- **Detección:** el panel de CPU del dashboard pasa a rojo; `HighCPUUsage` se dispara tras 2 min por encima del 90 %.
- **Métrica que lo indica:** `100*(1-avg(rate(node_cpu_seconds_total{mode="idle"}[1m])))` ≈ 100 % y `node_load1` > nº de CPUs.
- **Identificación de la causa:** `ps -eo pid,user,%cpu,comm --sort=-%cpu | head` → procesos `stress-ng`.
- **Recuperación:** `pkill stress-ng`. La CPU vuelve a su valor normal y la alerta se resuelve.
- **Tiempos:** [RELLENAR].

### Incidente 4 – Disco próximo a llenarse
- **Fallo:** `fallocate` de un fichero que deja `/` al 88 % (umbral 85 %).
- **Detección:** `DiskAlmostFull` (warning) tras 1 min.
- **Diagnóstico:** `df -h /`, `du -xh --max-depth=2 /var | sort -rh` y `find / -xdev -size +200M` → fichero grande en `/var/tmp`.
- **Recuperación:** borrar el fichero. Prevención: rotación de logs (logrotate), rotación de backups y la alerta temprana al 85 %.
- **Tiempos:** [RELLENAR].

**[CAPTURA]** para cada incidente: dashboard en rojo, alerta en Alertmanager, notificación en el móvil y vuelta a verde.

## 16. Fase 15 – Reinicio de la infraestructura

Tras `sudo reboot` se ejecuta `sudo sd-reinicio`, que comprueba que todos los servicios están `enabled` y `active` y lanza el *health check* completo.

Componentes configurados para arrancar solos (`systemctl enable`): `postgresql`, `servicedesk-api`, `nginx`, `prometheus`, `prometheus-node-exporter`, `prometheus-alertmanager`, `grafana-server`, `servicedesk-notifier`, `servicedesk-backup.timer` y `ufw`. El orden lo garantiza systemd: la API declara `After=postgresql.service`. Además, si arrancara antes, `Restart=on-failure` y la reconexión en cada petición lo resuelven.

**[CAPTURA]** salida de `sd-reinicio`.

## 17. Seguridad (mejoras en la Parte 2)

- Toda la pila de monitorización escucha solo en `127.0.0.1`; desde fuera solo se accede vía Nginx con TLS.
- Prometheus, Alertmanager y la descarga de evidencias requieren **autenticación HTTP Basic** (htpasswd); Grafana tiene su propio login con contraseña aleatoria y el registro de usuarios desactivado.
- `/metrics` de la API devuelve 403 desde fuera, para no revelar información interna.
- El notifier se ejecuta con `DynamicUser=yes` (usuario efímero sin privilegios).
- Las copias están en un directorio 700 de root; `pg_dump` usa autenticación *peer*, sin contraseñas en disco.
- fail2ban para SSH.

## 18. Ficha de operación (Fase 16)

Ver `docs/ficha_operacion.md`.

## 19. Conclusiones

[RELLENAR con tus palabras, por ejemplo:] Que una aplicación funcione no significa que el servicio esté bien operado. Con métricas, health checks, logs y alertas se puede responder en segundos a preguntas como “¿funciona?”, “¿va lento?” o “¿por qué ha fallado?”. Las simulaciones de incidentes muestran que el tiempo de detección depende sobre todo de los parámetros `for` y `scrape_interval`: hay un equilibrio entre detectar rápido y evitar falsas alarmas. Las copias solo sirven si se verifican y se prueba a restaurarlas. Medir el RTO real da confianza en que se puede recuperar el servicio.

**Mejoras implementadas (“otros aspectos”):** notificaciones push a app móvil (ntfy); despliegue reproducible con un único script idempotente; dashboard aprovisionado como código; métricas de negocio y de backups con su alerta; collector de systemd; inhibición de alertas; endurecimiento de systemd, SSH y fail2ban; recogida automática de evidencias.
