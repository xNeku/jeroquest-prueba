# Pasos para UO284416 (notas de trabajo, no se entregan)

## 1. Cuando vuelva la VM
Con la VPN conectada (FortiClient, portalfn.uniovi.es) y en Termux:
```
ssh uo284416@156.35.165.22
sudo apt-get install -y git
git clone -b claude/funny-fermat-zq4471 https://github.com/xNeku/jeroquest-prueba.git
sudo SERVER_IP=156.35.165.22 bash jeroquest-prueba/servicedesk/install.sh
```
Pasar la salida final. Contraseñas: `sudo cat /root/servicedesk-credenciales.txt`

## 2. Evidencias
```
sudo sd-todo           # se lanza en segundo plano (~40 min); si se corta el SSH sigue
sudo sd-todo --ver     # para ver cómo va (Ctrl+C solo deja de mirar)
```
Cuando ponga FIN:
```
sudo reboot            # esperar 2 min, volver a entrar
sudo sd-reinicio
sudo sd-resumen        # pasar toda esta salida
sudo sd-evidencias     # zip en https://156.35.165.22/entrega/
```
Mientras corre sd-todo, si estás en el Mac, aprovechar para las capturas de Grafana/Alertmanager durante la carga y los incidentes (p2_04, p2_05, p2_06, p2_07).

## 3. Capturas (desde el Mac, guardarlas con estos nombres)
Parte 1:
- `p1_01_web_listado.png` — la web con el listado de incidencias
- `p1_02_web_detalle.png` — detalle de una incidencia con comentarios
- `p1_03_swagger.png` — https://156.35.165.22/docs
- `p1_04_certificado.png` — detalles del certificado en el navegador
- `p1_05_redireccion.png` — terminal: `curl -I http://156.35.165.22/` (301)
- `p1_06_systemctl.png` — terminal: `systemctl status servicedesk-api`
- `p1_07_puertos_firewall.png` — terminal: `sudo ss -tlnp` y `sudo ufw status verbose`
- `p1_08_pruebas.png` — terminal: final de `sudo sd-pruebas`
- `p1_09_bd.png` — terminal: `sudo -u postgres psql -d servicedesk -c '\d incidents'`

Parte 2:
- `p2_01_dashboard_ok.png` — Grafana todo en verde
- `p2_02_targets.png` — Prometheus → Status → Targets
- `p2_03_reglas.png` — Prometheus → Alerts
- `p2_04_carga_grafana.png` — Grafana durante `sd-carga`
- `p2_05_incidente_dashboard.png` — Grafana en rojo durante un incidente
- `p2_06_alertmanager.png` — Alertmanager con una alerta activa
- `p2_07_movil.png` — notificación en el móvil (app ntfy)
- `p2_08_backup.png` — terminal: `systemctl list-timers servicedesk-backup.timer` y `sudo ls -lh /var/backups/servicedesk`
- `p2_09_restauracion.png` — terminal: final de `sudo sd-recuperacion`
- `p2_10_health_503.png` — `/health` con la base de datos caída
