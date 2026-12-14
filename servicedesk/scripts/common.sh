#!/usr/bin/env bash
# Funciones comunes para los scripts de operación de ServiceDesk.
EVID_DIR=${EVID_DIR:-/var/log/servicedesk/evidencias}
BASE_URL=${BASE_URL:-https://127.0.0.1}
AM_URL=${AM_URL:-http://127.0.0.1:9093}
PROM_URL=${PROM_URL:-http://127.0.0.1:9090}
mkdir -p "$EVID_DIR"

ts()   { date '+%Y-%m-%d %H:%M:%S'; }
now()  { date +%s; }
# Escribe en pantalla y en el fichero de evidencias $EVID (definido por cada script)
say()  { echo -e "[$(ts)] $*" | tee -a "${EVID:-/dev/null}"; }
hr()   { say "------------------------------------------------------------"; }
run()  { say "\$ $*"; "$@" 2>&1 | tee -a "${EVID:-/dev/null}"; return "${PIPESTATUS[0]}"; }
pause(){ if [[ "${PAUSE:-0}" == 1 ]]; then read -rp "   >> Pulsa Enter para continuar (momento para captura/vídeo) "; fi; }

need_root() { [[ $EUID -eq 0 ]] || { echo "Ejecuta con sudo: sudo $0 $*"; exit 1; }; }

http_code() { curl -sk -o /dev/null -w '%{http_code}' --max-time 5 "$1"; }

# Devuelve 0 si la alerta $1 está en estado "active" en Alertmanager
alert_firing() {
  curl -s --max-time 5 "$AM_URL/api/v2/alerts?active=true&silenced=false&inhibited=false" \
    | python3 -c "import json,sys; a=json.load(sys.stdin); sys.exit(0 if any(x['labels'].get('alertname')=='$1' for x in a) else 1)" 2>/dev/null
}
# Estado de una alerta en Prometheus: inactive / pending / firing
prom_alert_state() {
  curl -s --max-time 5 "$PROM_URL/api/v1/alerts" | python3 -c "
import json,sys
a=[x for x in json.load(sys.stdin)['data']['alerts'] if x['labels'].get('alertname')=='$1']
print(a[0]['state'] if a else 'inactive')" 2>/dev/null || echo "desconocido"
}
# Espera hasta que la alerta llegue a Alertmanager (máx $2 s). Devuelve segundos tardados.
wait_alert() {
  local name=$1 max=${2:-300} t0; t0=$(now)
  while (( $(now) - t0 < max )); do
    if alert_firing "$name"; then echo $(( $(now) - t0 )); return 0; fi
    printf '   ... %3ss  estado en Prometheus: %s\n' "$(( $(now) - t0 ))" "$(prom_alert_state "$name")" >&2
    sleep 5
  done
  echo -1; return 1
}
wait_resolved() {
  local name=$1 max=${2:-300} t0; t0=$(now)
  while (( $(now) - t0 < max )); do
    alert_firing "$name" || { echo $(( $(now) - t0 )); return 0; }
    sleep 5
  done
  echo -1; return 1
}
promq() { # valor instantáneo de una consulta PromQL
  curl -s --max-time 5 --data-urlencode "query=$1" "$PROM_URL/api/v1/query" | python3 -c "
import json,sys
r=json.load(sys.stdin)['data']['result']
print(r[0]['value'][1] if r else 'sin datos')" 2>/dev/null
}
