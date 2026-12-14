#!/usr/bin/env bash
# Comprobación rápida del estado de todo el servicio (para el operador).
# Uso: sudo healthcheck.sh        Devuelve 0 si todo está OK, 1 si algo falla.
source "$(dirname "$(readlink -f "$0")")/common.sh"
FAIL=0
ok()  { printf '  \e[32m[ OK ]\e[0m %s\n' "$*"; }
bad() { printf '  \e[31m[FALLO]\e[0m %s\n' "$*"; FAIL=1; }

echo "== Servicios systemd =="
for s in postgresql servicedesk-api nginx prometheus prometheus-node-exporter prometheus-alertmanager grafana-server servicedesk-notifier servicedesk-backup.timer; do
  if systemctl is-active --quiet "$s"; then ok "$s activo ($(systemctl is-enabled "$s" 2>/dev/null))"; else bad "$s NO activo"; fi
done

echo "== Endpoints =="
H=$(curl -sk --max-time 5 "$BASE_URL/health")
[[ "$H" == *'"status":"ok"'* ]] && ok "/health -> $H" || bad "/health -> ${H:-sin respuesta}"
c=$(http_code "$BASE_URL/");               [[ $c == 200 ]] && ok "Web (HTTPS) -> $c" || bad "Web -> $c"
c=$(http_code "$BASE_URL/api/incidents");  [[ $c == 200 ]] && ok "API /api/incidents -> $c" || bad "API -> $c"
c=$(http_code "http://127.0.0.1/");        [[ $c == 301 ]] && ok "HTTP redirige a HTTPS -> $c" || bad "HTTP -> $c"
c=$(http_code "$BASE_URL/grafana/api/health"); [[ $c == 200 ]] && ok "Grafana -> $c" || bad "Grafana -> $c"
c=$(http_code "$PROM_URL/-/healthy");      [[ $c == 200 ]] && ok "Prometheus -> $c" || bad "Prometheus -> $c"
c=$(http_code "$AM_URL/-/healthy");        [[ $c == 200 ]] && ok "Alertmanager -> $c" || bad "Alertmanager -> $c"

echo "== Monitorización =="
for j in node servicedesk-api alertmanager; do
  v=$(promq "up{job=\"$j\"}"); [[ $v == 1 ]] && ok "Prometheus scrapea $j" || bad "Target $j: $v"
done
n=$(promq 'count(ALERTS{alertstate="firing"})'); [[ $n == "sin datos" ]] && n=0
[[ $n == 0 ]] && ok "Sin alertas activas" || bad "$n alerta(s) activa(s)"

echo "== Recursos =="
echo "  CPU: $(promq '100*(1-avg(rate(node_cpu_seconds_total{mode="idle"}[1m])))' | cut -c1-5) %   RAM: $(promq '100*(1-node_memory_MemAvailable_bytes/node_memory_MemTotal_bytes)' | cut -c1-5) %   Disco /: $(df -h / | awk 'NR==2{print $5}')"
echo "  Último backup: $(ls -1t /var/backups/servicedesk/*.dump 2>/dev/null | head -1 || echo ninguno)"
exit $FAIL
