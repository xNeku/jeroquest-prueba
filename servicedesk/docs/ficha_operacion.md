# Ficha operativa – ServiceDesk
*Para el administrador que se haga cargo del servicio.*

## 1. Arquitectura y dependencias
```
Cliente ─HTTPS─> Nginx :443 ─┬─> /            web estática (/var/www/servicedesk)
                             ├─> /api /health  servicedesk-api 127.0.0.1:8000 ──> PostgreSQL 127.0.0.1:5432 (BD servicedesk)
                             ├─> /grafana/     Grafana 127.0.0.1:3000 ──> Prometheus
                             └─> /prometheus/ /alertmanager/  (usuario operador)
Node Exporter :9100 ─┐
API /metrics ────────┴─> Prometheus :9090 ─> Alertmanager :9093 ─> notifier :9095 ─> alerts.log + móvil (ntfy)
servicedesk-backup.timer (cada 6 h) ─> /var/backups/servicedesk
```
**Si cae PostgreSQL, la API responde 503. Si cae la API, Nginx responde 502. Si cae Nginx, no hay servicio externo.**

| Servicio systemd | Función | Config |
|---|---|---|
| `nginx` | Entrada HTTPS | `/etc/nginx/sites-available/servicedesk` |
| `servicedesk-api` | API | `/opt/servicedesk/app`, `/etc/servicedesk/servicedesk.env` |
| `postgresql` | BD | `ALTER SYSTEM` (`postgresql.auto.conf`) |
| `prometheus`, `prometheus-node-exporter`, `prometheus-alertmanager` | Monitorización | `/etc/prometheus/`, `/etc/default/prometheus*` |
| `grafana-server` | Dashboard | `/etc/systemd/system/grafana-server.service.d/servicedesk.conf` |
| `servicedesk-notifier` | Notificaciones | `/etc/servicedesk/notifier.env` |
| `servicedesk-backup.timer` | Copias | `/opt/servicedesk/scripts/backup.sh` |

Credenciales: `sudo cat /root/servicedesk-credenciales.txt`

## 2. ¿Está sano el servicio?
```bash
sudo sd-health                      # resumen completo, código de salida 0 = OK
curl -k https://localhost/health    # {"status":"ok","database":"ok"}
```
Dashboard Grafana: la fila **Estado general** tiene que estar toda en verde y con 0 alertas activas.

## 3. ¿Dónde miro cuando falla?
| Síntoma | Mirar |
|---|---|
| Web no carga / 502 | `systemctl status servicedesk-api nginx`, `tail /var/log/nginx/servicedesk_error.log` |
| 503 “Base de datos no disponible” | `curl -k https://localhost/health`, `systemctl status postgresql`, `journalctl -u 'postgresql*'` |
| Errores 500 | `journalctl -u servicedesk-api -p err --since -1h`, `/var/log/postgresql/*.log` |
| Lentitud | Grafana: latencia p95, CPU, RAM; `top`; consultas lentas en el log de PostgreSQL (> 250 ms) |
| Alerta recibida | Alertmanager `https://IP/alertmanager/`, `/var/log/servicedesk-alerts/alerts.log` |
| Arranque | `journalctl -b`, `systemctl --failed` |

## 4. Principales alertas
| Alerta | Sev. | Primera acción |
|---|---|---|
| ServiceDeskAPIDown | critical | `systemctl status/start servicedesk-api`; revisar el journal |
| ServiceDeskDatabaseDown | critical | `systemctl status/start postgresql`; comprobar el disco |
| ServiceDeskHighErrorRate | critical | `journalctl -u servicedesk-api -p err`; ¿BD lenta o caída? |
| HighCPUUsage | warning | `ps -eo pid,user,%cpu,comm --sort=-%cpu \| head` |
| HighMemoryUsage | warning | `ps --sort=-%mem \| head`; `free -h` |
| DiskAlmostFull / DiskCritical | warn/crit | `df -h`; `du -xh --max-depth=2 / \| sort -rh \| head`; `journalctl --vacuum-size=200M` |
| ServiceDeskHighLatency | warning | Mirar CPU/BD; consultas lentas |
| ServiceDeskBackupTooOld | warning | `systemctl status servicedesk-backup.service`; `journalctl -t servicedesk-backup` |

## 5. Procedimiento de recuperación (servicio caído)
1. `sudo sd-health` para ver qué componente falla.
2. `sudo systemctl restart <componente>`. Orden si hay que levantar todo: `postgresql` → `servicedesk-api` → `nginx`.
3. Si no arranca: `journalctl -u <componente> -n 50` y corregir (configuración, disco, permisos).
4. `sudo sd-health` hasta que todo esté en OK y la alerta pase a *resolved*.
5. Si la VM está dañada sin remedio: VM nueva → `git clone` → `sudo bash install.sh` → restaurar la última copia.

## 6. Procedimiento de restauración de datos
```bash
sudo ls -lt /var/backups/servicedesk/            # elegir copia
sudo sd-restore                                  # la más reciente
sudo sd-restore /var/backups/servicedesk/servicedesk-AAAAMMDD-HHMMSS.dump
```
El script verifica el SHA-256, para la API, recrea la BD, restaura, arranca la API y comprueba `/health`. RPO 6 h, RTO objetivo 30 min.

## 7. Comandos esenciales
```bash
sudo systemctl status|restart servicedesk-api|postgresql|nginx|prometheus|grafana-server
sudo journalctl -u servicedesk-api -f              # log de la API en vivo
sudo tail -f /var/log/nginx/servicedesk_access.log
sudo sd-backup                                     # copia manual
systemctl list-timers servicedesk-backup.timer     # próxima copia
sudo ss -tlnp ; sudo ufw status verbose            # puertos y firewall
sudo -u postgres psql -d servicedesk               # consola SQL
sudo sd-evidencias                                 # empaquetar logs y config
```
