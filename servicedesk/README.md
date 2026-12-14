# ServiceDesk

Servicio de gestión de incidencias desplegado sobre una máquina virtual Ubuntu: interfaz web, API REST (FastAPI), PostgreSQL, Nginx con HTTPS, gestión con systemd y sistema de operación con Prometheus, Node Exporter, Alertmanager y Grafana.

## Estructura

```
servicedesk/
├── install.sh                 # despliegue completo
├── app/                       # API REST y esquema de la base de datos
├── web/index.html             # interfaz web
├── config/
│   ├── nginx/                 # reverse proxy y HTTPS
│   ├── systemd/               # servicedesk-api, backup (servicio + timer), notifier
│   ├── prometheus/            # configuración y reglas de alerta
│   ├── alertmanager/          # rutas y receptor
│   └── grafana/               # datasource y dashboard
├── scripts/                   # backup, restauración, health check, pruebas, carga, incidentes
└── docs/                      # memorias y ficha operativa
```

## Despliegue

```bash
sudo SERVER_IP=<ip_de_la_vm> bash install.sh
```

El script se puede ejecutar varias veces sin efectos adversos. Las contraseñas generadas quedan en `/root/servicedesk-credenciales.txt` (solo root).

| URL | Servicio |
|---|---|
| `https://IP/` | Interfaz web |
| `https://IP/docs` | Documentación de la API (Swagger) |
| `https://IP/health` | Estado del servicio |
| `https://IP/grafana/` | Dashboard |
| `https://IP/prometheus/`, `https://IP/alertmanager/` | Monitorización (usuario `operador`) |

## Comandos de operación

| Comando | Uso |
|---|---|
| `sudo sd-health` | Estado de todos los componentes |
| `sudo sd-pruebas` | Pruebas funcionales, de integración, de recuperación y de seguridad |
| `sudo sd-carga` | Prueba de carga escalonada |
| `sudo sd-backup` / `sudo sd-restore [fichero]` | Copia y restauración de la base de datos |
| `sudo sd-recuperacion` | Prueba controlada de recuperación con medición del RTO |
| `sudo sd-incidente 1..4` | Simulación de incidentes (API, base de datos, CPU, disco) |
| `sudo sd-reinicio` | Comprobación tras reiniciar la máquina |
| `sudo sd-evidencias` | Empaqueta configuración, logs y evidencias |
| `sudo sd-todo` | Ejecuta en segundo plano todas las pruebas, la carga, la recuperación y los cuatro incidentes (`sudo sd-todo --ver` para seguirlo) |
| `sudo sd-resumen` | Muestra en un bloque los resultados de todas las pruebas |

Las evidencias de cada script se guardan en `/var/log/servicedesk/evidencias/`.
