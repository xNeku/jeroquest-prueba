#!/usr/bin/env bash
# Fase 14: simulación de incidentes con medición de tiempos.
#   Fallo -> Detección -> Alerta -> Diagnóstico -> Recuperación -> Comprobación
# Uso: sudo incidente.sh 1|2|3|4        (PAUSE=1 para pararse en cada paso y grabar)
#   1 = API caída               (systemctl stop servicedesk-api)
#   2 = Base de datos parada    (systemctl stop postgresql)
#   3 = CPU elevada             (stress-ng en todos los núcleos)
#   4 = Disco próximo a llenarse (fichero de relleno hasta superar el 85 %)
source "$(dirname "$(readlink -f "$0")")/common.sh"; need_root
N=${1:-}; [[ $N =~ ^[1-4]$ ]] || { sed -n 2,9p "$0"; exit 1; }
EVID="$EVID_DIR/incidente${N}_$(date +%Y%m%d-%H%M%S).log"
B=$BASE_URL

estado() {
  say "   /health            -> $(curl -sk --max-time 5 -w ' [HTTP %{http_code}]' "$B/health")"
  say "   GET /api/incidents -> HTTP $(http_code "$B/api/incidents")"
  say "   up{api}=$(promq 'up{job="servicedesk-api"}')  db_up=$(promq 'servicedesk_db_up')  CPU=$(promq '100*(1-avg(rate(node_cpu_seconds_total{mode="idle"}[1m])))' | cut -c1-5)%  Disco/=$(df / --output=pcent | tail -1 | tr -d ' ')"
}
fases() { # $1=nombre alerta, $2=acción recuperación (función)
  local alert=$1 recover=$2 det res
  hr; say "2) DETECCIÓN + 3) ALERTA: esperando a que Prometheus dispare '$alert' y llegue a Alertmanager..."
  det=$(wait_alert "$alert" 420); T_ALERT=$(now)
  if [[ $det -ge 0 ]]; then say "   ALERTA '$alert' ACTIVA en Alertmanager tras ${det}s desde el fallo"
  else say "   (la alerta no llegó en el tiempo máximo)"; fi
  sleep 3
  say "   Notificaciones recibidas por el receptor (alerts.log):"
  grep "$alert" /var/log/servicedesk-alerts/alerts.log 2>/dev/null | tail -3 | while read -r l; do say "     $l"; done
  pause
  hr; say "4) DIAGNÓSTICO"
  diagnostico
  pause
  hr; say "5) RECUPERACIÓN"
  $recover
  T_FIXED=$(now)
  hr; say "6) COMPROBACIÓN"
  for _ in $(seq 1 30); do [[ $(http_code "$B/health") == 200 ]] && break; sleep 2; done
  estado
  res=$(wait_resolved "$alert" 300)
  say "   Alerta '$alert' resuelta en Alertmanager ${res}s después de la recuperación"
  hr
  say "TIEMPOS: fallo->alerta = $(( T_ALERT - T0 ))s | fallo->servicio recuperado = $(( T_FIXED - T0 ))s | detección->recuperación = $(( T_FIXED - T_ALERT ))s"
  say "Evidencia guardada en $EVID"
}

say "======== INCIDENTE $N ========"
say "Estado inicial:"; estado; pause
T0=$(now)

case $N in
1)
  say "1) FALLO: se detiene la API"; run systemctl stop servicedesk-api
  say "   Lo que ve el usuario:"; estado
  diagnostico() {
    run systemctl status servicedesk-api --no-pager -n 5
    say "   Log de Nginx (errores al contactar con la API):"; run tail -n 3 /var/log/nginx/servicedesk_error.log
    say "   Journal de la API:"; run journalctl -u servicedesk-api -n 5 --no-pager
    say "   Causa: el servicio servicedesk-api está detenido (inactive)."
  }
  recuperar() { run systemctl start servicedesk-api; }
  fases ServiceDeskAPIDown recuperar ;;
2)
  say "1) FALLO: se detiene PostgreSQL"; run systemctl stop postgresql
  sleep 2; say "   Lo que ve el usuario (la web muestra 'Servicio degradado' y la API devuelve 503):"; estado
  diagnostico() {
    say "   /health indica database=error:"; run curl -sk "$B/health"; echo
    say "   Logs de la API:"; run journalctl -u servicedesk-api -n 5 --no-pager
    say "   Estado de PostgreSQL:"; run systemctl status postgresql --no-pager -n 3
    run bash -c "journalctl -u 'postgresql*' -n 5 --no-pager"
    say "   Métrica servicedesk_db_up = $(promq servicedesk_db_up)"
    say "   Causa: PostgreSQL detenido; la API sigue viva pero no puede acceder a los datos."
  }
  recuperar() { run systemctl start postgresql; }
  fases ServiceDeskDatabaseDown recuperar ;;
3)
  CORES=$(nproc)
  say "1) FALLO: carga artificial de CPU con stress-ng en $CORES núcleos durante 8 min"
  stress-ng --cpu "$CORES" --timeout 480s --quiet & STRESS=$!
  sleep 20; estado
  diagnostico() {
    say "   Métrica que lo indica: 100*(1-avg(rate(node_cpu_seconds_total{mode=\"idle\"}[1m]))) = $(promq '100*(1-avg(rate(node_cpu_seconds_total{mode="idle"}[1m])))' | cut -c1-5)%"
    say "   Carga del sistema: $(cat /proc/loadavg)"
    say "   Procesos que más CPU consumen (identificación de la causa):"
    run bash -c "ps -eo pid,user,%cpu,%mem,comm --sort=-%cpu | head -6"
    say "   Causa: procesos stress-ng consumiendo el 100 % de la CPU."
  }
  recuperar() { say "   Se terminan los procesos culpables"; run pkill stress-ng; wait $STRESS 2>/dev/null; }
  fases HighCPUUsage recuperar ;;
4)
  FILL=/var/tmp/relleno_incidente4.bin
  read -r SIZE AVAIL < <(df -B1 --output=size,avail / | tail -1)
  TARGET=$(( SIZE * 88 / 100 ))           # dejar el disco al 88 %
  USED=$(( SIZE - AVAIL ))
  NEED=$(( TARGET - USED ))
  if (( NEED <= 0 )); then say "El disco ya supera el 88 %"; NEED=0; fi
  say "1) FALLO: se crea $FILL de $((NEED/1024/1024)) MiB para llevar / al 88 % (umbral de alerta: 85 %)"
  (( NEED > 0 )) && run fallocate -l "$NEED" "$FILL"
  run df -h /
  diagnostico() {
    say "   Métrica: uso de / = $(promq '100*(1-node_filesystem_avail_bytes{mountpoint="/"}/node_filesystem_size_bytes{mountpoint="/"})' | cut -c1-5)%"
    say "   Directorios que más ocupan:"
    run bash -c "du -xh --max-depth=2 /var 2>/dev/null | sort -rh | head -5"
    run bash -c "find / -xdev -type f -size +200M -printf '%s %p\n' 2>/dev/null | sort -rn | head -3"
    say "   Causa: fichero de gran tamaño en /var/tmp."
  }
  recuperar() { run rm -f "$FILL"; run df -h /; }
  fases DiskAlmostFull recuperar ;;
esac
