# Guion de los vídeos (máx. 5 min cada uno)

Prepáralo en el Mac: un navegador con pestañas abiertas y una terminal con `ssh` a la VM.
Pestañas: `https://156.35.165.22/` · `/docs` · `/grafana/` · `/alertmanager/` · la app ntfy en el móvil o la tablet.

## Vídeo Parte 1 – Despliegue (≈ 4–5 min)
| Tiempo | Qué enseñar | Qué decir |
|---|---|---|
| 0:00 | Diagrama de arquitectura (memoria) | “Cliente → Nginx con HTTPS → web y API → PostgreSQL. Solo están abiertos el 22, el 80 y el 443.” |
| 0:30 | Terminal: `sudo ss -tlnp` y `sudo ufw status` | “La API (8000) y PostgreSQL (5432) solo escuchan en 127.0.0.1.” |
| 1:00 | Navegador: `http://IP` → redirige a https; candado o detalles del certificado | “HTTP redirige a HTTPS. El certificado es autofirmado y tiene la IP en el SAN.” |
| 1:30 | Web: crear una incidencia, abrirla, cambiar el estado y añadir un comentario | “La web solo usa la API REST.” |
| 2:30 | `/docs` (Swagger): GET /api/incidents con *Try it out* | “Documentación automática: endpoints, parámetros, esquemas y códigos.” |
| 3:00 | Terminal: `curl -k https://IP/api/incidents/1` y un `curl -X POST` | Uso con curl |
| 3:20 | `sudo systemctl status servicedesk-api` → `restart` → status | “Servicio systemd con usuario sin privilegios y reinicio automático.” |
| 3:50 | `sudo tail -3 /var/log/nginx/servicedesk_access.log` y `sudo journalctl -u servicedesk-api -n 5` | Logs |
| 4:15 | `sudo sd-pruebas` (resultado final) | “Todas las pruebas: funcionales, de integración, de recuperación y de seguridad.” |

## Vídeo Parte 2 – Operación (≈ 5 min)
| Tiempo | Qué enseñar | Qué decir |
|---|---|---|
| 0:00 | Grafana, dashboard “ServiceDesk – Operación” todo en verde | “Fila de estado general, aplicación y sistema. Con un vistazo se sabe si el servicio está bien.” |
| 0:40 | Prometheus → Targets (todos UP) y Alerts (reglas) | Recogida de métricas y reglas de alerta |
| 1:00 | Terminal: `sudo PAUSE=1 sd-incidente 2` (BD parada) | “Paro PostgreSQL…” |
| 1:20 | Web: “Servicio degradado”; `/health` → 503 | “Esto es lo que ve el usuario.” |
| 1:40 | Grafana: BD en rojo; Alertmanager: alerta *firing*; **notificación en el móvil** | “Detección y alerta en unos 45 s, notificación push.” |
| 2:30 | Pulsar Enter: diagnóstico → recuperación → todo verde y notificación RESUELTA | “Diagnóstico con logs y recuperación.” |
| 3:10 | (Opcional, ya grabado antes) incidente 3 con CPU en rojo en Grafana | Saturación de CPU |
| 3:40 | `sudo sd-recuperacion` (resumen final con el RTO) | “Backup, pérdida simulada, restauración en X s frente al RTO objetivo de 30 min.” |
| 4:20 | `systemctl list-timers servicedesk-backup.timer`, `ls -lh /var/backups/servicedesk` | Política de backup automatizada |
| 4:40 | Fin | Resumen |

Consejo: ejecuta antes `sudo sd-carga` y los incidentes 1, 3 y 4 sin grabar. Así tendrás las evidencias en los logs y el dashboard con historial bonito; en el vídeo basta con un incidente en directo.
