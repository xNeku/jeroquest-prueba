#!/usr/bin/env bash
# Fase 11 (Parte 1): pruebas funcionales, de integración, de recuperación y de seguridad.
# Uso: sudo pruebas_parte1.sh [IP_PUBLICA]
# Genera evidencias en /var/log/servicedesk/evidencias/pruebas_parte1_*.log
source "$(dirname "$(readlink -f "$0")")/common.sh"; need_root
IP=${1:-$(hostname -I | awk '{print $1}')}
EVID="$EVID_DIR/pruebas_parte1_$(date +%Y%m%d-%H%M%S).log"
PASS=0; FAILN=0
check() { if [[ "$2" == "$3" ]]; then say "  ✔ $1 (esperado $3, obtenido $2)"; PASS=$((PASS+1)); else say "  ✘ $1 (esperado $3, obtenido $2)"; FAILN=$((FAILN+1)); fi; }
J='Content-Type: application/json'
B="https://$IP"

say "PRUEBAS PARTE 1 contra $B"; hr
say "1) PRUEBAS FUNCIONALES (curl -> Nginx -> API -> PostgreSQL)"
R=$(curl -sk -XPOST "$B/api/incidents" -H "$J" -d '{"title":"Prueba funcional","description":"Creada por pruebas_parte1.sh","priority":"high"}')
say "   POST /api/incidents -> $R"
ID=$(python3 -c "import json,sys; print(json.loads(sys.argv[1])['id'])" "$R" 2>/dev/null)
check "Crear incidencia" "$([[ -n $ID ]] && echo ok)" ok
check "Consultar incidencia" "$(http_code "$B/api/incidents/$ID")" 200
check "Listar incidencias" "$(http_code "$B/api/incidents")" 200
R=$(curl -sk -XPUT "$B/api/incidents/$ID" -H "$J" -d '{"status":"in_progress"}'); say "   PUT -> $R"
check "Modificar incidencia (estado)" "$(python3 -c "import json,sys; print(json.loads(sys.argv[1])['status'])" "$R" 2>/dev/null)" in_progress
R=$(curl -sk -XPOST "$B/api/incidents/$ID/comments" -H "$J" -d '{"user_id":1,"comment":"Comentario de prueba"}'); say "   POST comment -> $R"
check "Añadir comentario" "$(curl -sk -o /dev/null -w '%{http_code}' "$B/api/incidents/$ID/comments")" 200
check "Eliminar incidencia" "$(curl -sk -o /dev/null -w '%{http_code}' -XDELETE "$B/api/incidents/$ID")" 204
check "Incidencia eliminada -> 404" "$(http_code "$B/api/incidents/$ID")" 404
check "Datos no válidos -> 422" "$(curl -sk -o /dev/null -w '%{http_code}' -XPOST "$B/api/incidents" -H "$J" -d '{}')" 422
hr
say "2) PRUEBAS DE INTEGRACIÓN Web -> API -> PostgreSQL"
check "Interfaz web servida por Nginx" "$(http_code "$B/")" 200
TITLE="integracion-$(date +%s)"
curl -sk -XPOST "$B/api/incidents" -H "$J" -d "{\"title\":\"$TITLE\"}" >/dev/null
N=$(runuser -u postgres -- psql -tA -d servicedesk -c "SELECT count(*) FROM incidents WHERE title='$TITLE'")
check "Lo creado vía API está en PostgreSQL" "$N" 1
runuser -u postgres -- psql -q -d servicedesk -c "DELETE FROM incidents WHERE title='$TITLE'"
check "Swagger /docs accesible" "$(http_code "$B/docs")" 200
check "/health OK" "$(http_code "$B/health")" 200
hr
say "3) PRUEBAS DE RECUPERACIÓN"
run systemctl restart servicedesk-api
for _ in $(seq 1 20); do [[ $(http_code "$B/health") == 200 ]] && break; sleep 1; done
check "API operativa tras restart" "$(http_code "$B/health")" 200
PID=$(systemctl show -p MainPID --value servicedesk-api); say "   Matando el proceso de la API (kill -9 $PID) para probar Restart=on-failure"
kill -9 "$PID"; sleep 6
check "systemd la relanza sola" "$(systemctl is-active servicedesk-api)" active
for s in postgresql servicedesk-api nginx; do check "$s habilitado en el arranque" "$(systemctl is-enabled $s)" enabled; done
hr
say "4) PRUEBAS DE SEGURIDAD"
check "HTTP redirige a HTTPS" "$(http_code "http://$IP/")" 301
check "Puerto API 8000 NO accesible desde IP pública" "$(timeout 3 bash -c "echo > /dev/tcp/$IP/8000" 2>/dev/null && echo abierto || echo cerrado)" cerrado
check "PostgreSQL 5432 NO accesible desde IP pública" "$(timeout 3 bash -c "echo > /dev/tcp/$IP/5432" 2>/dev/null && echo abierto || echo cerrado)" cerrado
check "/metrics no expuesto por Nginx" "$(http_code "$B/metrics")" 403
check "API se ejecuta como usuario sin privilegios" "$(ps -o user= -p "$(systemctl show -p MainPID --value servicedesk-api)")" servicedesk
check "Firewall activo" "$(ufw status | head -1 | awk '{print $2}')" active
say "   Puertos en escucha:"; run ss -tlnp
say "   Reglas del firewall:"; run ufw status verbose
hr
say "RESULTADO: $PASS correctas, $FAILN fallidas. Evidencia: $EVID"
