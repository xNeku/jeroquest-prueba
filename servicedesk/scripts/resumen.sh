#!/usr/bin/env bash
# Resumen de los resultados de todas las evidencias, en un solo bloque.
source "$(dirname "$(readlink -f "$0")")/common.sh"; need_root
last() { ls -1t "$EVID_DIR"/$1 2>/dev/null | head -1; }

echo "===== MÁQUINA ====="
echo "$(hostname) | $(. /etc/os-release; echo "$PRETTY_NAME") | kernel $(uname -r) | $(nproc) CPU | RAM $(free -h | awk '/Mem/{print $2}') | disco $(df -h / | awk 'NR==2{print $2" ("$5" usado)"}')"
echo "PostgreSQL $(runuser -u postgres -- psql -tAc 'show server_version' 2>/dev/null) | Nginx $(nginx -v 2>&1 | cut -d/ -f2) | Python $(python3 -V 2>&1 | cut -d' ' -f2) | Prometheus $(prometheus --version 2>&1 | awk 'NR==1{print $3}') | Grafana $(dpkg-query -W -f='${Version}' grafana 2>/dev/null)"

echo; echo "===== PRUEBAS PARTE 1 ====="
f=$(last 'pruebas_parte1_*.log'); [[ -n $f ]] && { grep -E '✘' "$f"; grep 'RESULTADO' "$f"; } || echo "sin ejecutar"

echo; echo "===== CARGA (concurrencia, peticiones, req/s, media ms, p50, p95, p99, errores, cpu %, ram %) ====="
f=$(last 'carga_*.csv'); [[ -n $f ]] && tail -n +2 "$f" || echo "sin ejecutar"

echo; echo "===== RECUPERACIÓN ====="
f=$(last 'recuperacion_*.log'); [[ -n $f ]] && grep -E 'Incidencias antes|RTO conseguido|Restauración completada|INSTANTE DEL DESASTRE' "$f" | sed 's/^\[[^]]*\] *//' || echo "sin ejecutar"

echo; echo "===== INCIDENTES ====="
for i in 1 2 3 4; do
  f=$(last "incidente${i}_*.log")
  if [[ -n $f ]]; then
    echo "Incidente $i: $(grep -h 'TIEMPOS' "$f" | sed 's/^.*TIEMPOS: //')"
    grep -h -E 'ALERTA .* ACTIVA|resuelta en Alertmanager' "$f" | sed 's/^\[[^]]*\] */   /'
  else echo "Incidente $i: sin ejecutar"; fi
done

echo; echo "===== REINICIO ====="
f=$(last 'reinicio_*.log'); [[ -n $f ]] && grep -E 'FALLO|enabled=' "$f" | sed 's/^\[[^]]*\] *//' | awk '{print $1, $2, $3}' || echo "sin ejecutar"

echo; echo "===== NOTIFICACIONES (últimas) ====="
tail -n 12 /var/log/servicedesk-alerts/alerts.log 2>/dev/null | cut -c1-170

echo; echo "===== BACKUPS ====="
ls -lh /var/backups/servicedesk/*.dump 2>/dev/null | tail -3 | awk '{print $5, $9}'
systemctl list-timers servicedesk-backup.timer --no-pager 2>/dev/null | sed -n 2p

echo; echo "===== LOGS DE EJEMPLO ====="
tail -n 3 /var/log/nginx/servicedesk_access.log 2>/dev/null | cut -c1-200
awk '$9 >= 500' /var/log/nginx/servicedesk_access.log 2>/dev/null | tail -n 2 | cut -c1-200
journalctl -u servicedesk-api --no-pager -o short-iso 2>/dev/null | grep -E 'iniciada|ERROR' | tail -n 4 | cut -c1-200
tail -n 3 /var/log/postgresql/postgresql-*-main.log 2>/dev/null | cut -c1-200
