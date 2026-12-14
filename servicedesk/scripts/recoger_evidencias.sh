#!/usr/bin/env bash
# Recoge configuración, logs de ejemplo y evidencias en un zip para la entrega.
# El zip queda descargable en https://IP/entrega/ (usuario/contraseña de operación)
source "$(dirname "$(readlink -f "$0")")/common.sh"; need_root
STAMP=$(date +%Y%m%d-%H%M%S)
W=$(mktemp -d)/servicedesk-entrega; mkdir -p "$W"/{config,logs,evidencias,sistema}
cp -r /opt/servicedesk/repo/servicedesk/{app,web,scripts,config,docs} "$W/" 2>/dev/null
# Configuración realmente desplegada en la máquina
cp /etc/nginx/sites-available/servicedesk "$W/config/nginx-desplegado.conf"
cp /etc/systemd/system/servicedesk-* "$W/config/" 2>/dev/null
cp /etc/prometheus/prometheus.yml /etc/prometheus/alertmanager.yml "$W/config/" 2>/dev/null
cp -r /etc/prometheus/rules "$W/config/" 2>/dev/null
cp /etc/default/prometheus* "$W/config/" 2>/dev/null
cp /etc/ssh/sshd_config.d/servicedesk.conf "$W/config/sshd-servicedesk.conf" 2>/dev/null
# Logs de ejemplo
tail -n 300 /var/log/nginx/servicedesk_access.log > "$W/logs/nginx_access.log" 2>/dev/null
tail -n 100 /var/log/nginx/servicedesk_error.log  > "$W/logs/nginx_error.log" 2>/dev/null
journalctl -u servicedesk-api -n 300 --no-pager   > "$W/logs/api_journal.log"
journalctl -u 'postgresql*' -n 100 --no-pager      > "$W/logs/postgresql_journal.log"
tail -n 200 /var/log/postgresql/*.log              > "$W/logs/postgresql.log" 2>/dev/null
journalctl -t servicedesk-backup -t servicedesk-restore -n 100 --no-pager > "$W/logs/backup_restore.log"
cp /var/log/servicedesk-alerts/alerts.log "$W/logs/" 2>/dev/null
journalctl -u prometheus -u prometheus-alertmanager -n 100 --no-pager > "$W/logs/monitorizacion_journal.log"
cp -r "$EVID_DIR"/* "$W/evidencias/" 2>/dev/null
# Datos del sistema (características de la máquina)
{ echo "== hostnamectl"; hostnamectl; echo; echo "== CPU"; lscpu | head -15; echo; echo "== Memoria"; free -h
  echo; echo "== Disco"; df -h -x tmpfs; echo; echo "== Red"; ip -br addr; echo; echo "== Puertos"; ss -tlnp
  echo; echo "== Firewall"; ufw status verbose; echo; echo "== Servicios"; systemctl list-units 'servicedesk*' postgresql nginx 'prometheus*' grafana-server --no-pager
  echo; echo "== Timers"; systemctl list-timers --no-pager; echo; echo "== Copias"; ls -lh /var/backups/servicedesk/
} > "$W/sistema/maquina.txt" 2>&1
mkdir -p /var/www/entrega
( cd "$(dirname "$W")" && zip -qr "/var/www/entrega/servicedesk-entrega-$STAMP.zip" servicedesk-entrega )
chmod 644 /var/www/entrega/*.zip
rm -rf "$(dirname "$W")"
echo "Zip creado: /var/www/entrega/servicedesk-entrega-$STAMP.zip"
echo "Descárgalo en: https://$(hostname -I | awk '{print $1}')/entrega/"
