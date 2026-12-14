#!/usr/bin/env bash
# Fase 9/10: pruebas de carga con ApacheBench (ab) contra la propia VM.
# Ejecuta escalones de concurrencia y registra peticiones/s, latencia, errores,
# CPU y memoria (leídas de Prometheus) en una tabla CSV.
# Uso: sudo loadtest.sh [peticiones_por_escalon]
source "$(dirname "$(readlink -f "$0")")/common.sh"
N=${1:-2000}
LEVELS=${LEVELS:-"1 5 10 25 50 100"}
URL=${URL:-https://127.0.0.1/api/incidents}
STAMP=$(date +%Y%m%d-%H%M%S)
EVID="$EVID_DIR/carga_$STAMP.log"; CSV="$EVID_DIR/carga_$STAMP.csv"
echo "concurrencia,peticiones,req_por_s,lat_media_ms,p50_ms,p95_ms,p99_ms,errores,cpu_pct,ram_pct" > "$CSV"

say "PRUEBA DE CARGA contra $URL ($N peticiones por escalón; concurrencia: $LEVELS)"
say "Inicio: $(date)  -> anota esta hora para buscarla en Grafana"
for c in $LEVELS; do
  hr; say "Concurrencia $c"
  OUT=$(ab -k -q -n "$N" -c "$c" "$URL" 2>&1)
  echo "$OUT" >> "$EVID"
  rps=$(awk '/Requests per second/{print $4}' <<<"$OUT")
  mean=$(awk '/Time per request/ && /\(mean\)/{print $4; exit}' <<<"$OUT")
  p50=$(awk '$1=="50%"{print $2}' <<<"$OUT"); p95=$(awk '$1=="95%"{print $2}' <<<"$OUT"); p99=$(awk '$1=="99%"{print $2}' <<<"$OUT")
  fail=$(awk '/Failed requests/{print $3}' <<<"$OUT"); non2xx=$(awk '/Non-2xx responses/{print $3}' <<<"$OUT")
  err=$(( ${fail:-0} + ${non2xx:-0} ))
  cpu=$(promq '100*(1-avg(rate(node_cpu_seconds_total{mode="idle"}[30s])))' | cut -c1-5)
  ram=$(promq '100*(1-node_memory_MemAvailable_bytes/node_memory_MemTotal_bytes)' | cut -c1-5)
  say "  req/s=$rps  media=${mean}ms  p50=${p50}ms  p95=${p95}ms  p99=${p99}ms  errores=$err  CPU=${cpu}%  RAM=${ram}%"
  echo "$c,$N,$rps,$mean,$p50,$p95,$p99,$err,$cpu,$ram" >> "$CSV"
  sleep 10   # pausa para que se distingan los escalones en Grafana
done
hr; say "Fin: $(date)"
say "Resumen (CSV: $CSV):"; awk -F, '{printf "%-13s%-11s%-11s%-14s%-8s%-8s%-8s%-9s%-9s%s\n",$1,$2,$3,$4,$5,$6,$7,$8,$9,$10}' "$CSV" | tee -a "$EVID"
say "Punto de saturación: escalón a partir del cual req/s deja de crecer y la latencia p95 se dispara."
