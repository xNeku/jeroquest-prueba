#!/usr/bin/env bash
# Fase 15 / Prueba de recuperación Parte 1: ejecutar justo después de "sudo reboot".
# Demuestra que todo arranca solo, sin intervención manual.
source "$(dirname "$(readlink -f "$0")")/common.sh"; need_root
EVID="$EVID_DIR/reinicio_$(date +%Y%m%d-%H%M%S).log"
say "COMPROBACIÓN TRAS REINICIO"
run uptime
run bash -c "who -b"
say "Servicios habilitados para arrancar automáticamente:"
for s in postgresql servicedesk-api nginx prometheus prometheus-node-exporter prometheus-alertmanager grafana-server servicedesk-notifier servicedesk-backup.timer ufw; do
  say "   $(printf '%-26s' $s) enabled=$(systemctl is-enabled $s 2>/dev/null)  active=$(systemctl is-active $s)  desde=$(systemctl show -p ActiveEnterTimestamp --value $s)"
done
hr
say "Esperando 40 s a que Prometheus haga varias recogidas..."; sleep 40
"$(dirname "$(readlink -f "$0")")/healthcheck.sh" 2>&1 | tee -a "$EVID"
say "Evidencia: $EVID"
