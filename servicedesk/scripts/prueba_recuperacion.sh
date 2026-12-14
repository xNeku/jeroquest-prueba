#!/usr/bin/env bash
# Fases 12 y 13: prueba controlada de recuperación y medición del RTO real.
#   1. Crear información  2. Copia  3. Simular pérdida  4. Restaurar  5. Comprobar
# Uso: sudo prueba_recuperacion.sh          (PAUSE=1 para parar en cada paso)
source "$(dirname "$(readlink -f "$0")")/common.sh"; need_root
DIR=$(dirname "$(readlink -f "$0")")
EVID="$EVID_DIR/recuperacion_$(date +%Y%m%d-%H%M%S).log"
RTO_OBJ=${RTO_OBJ:-1800}   # 30 minutos
J='Content-Type: application/json'
cnt() { runuser -u postgres -- psql -tA -d servicedesk -c "SELECT count(*) FROM incidents"; }

say "PRUEBA DE RECUPERACIÓN (RTO objetivo: $((RTO_OBJ/60)) min)"; hr
say "1) Crear información en la aplicación"
for i in 1 2 3; do
  curl -sk -XPOST "$BASE_URL/api/incidents" -H "$J" \
    -d "{\"title\":\"Dato importante $i (prueba backup)\",\"priority\":\"critical\"}" >/dev/null
done
say "   Incidencias en la BD: $(cnt)"
run bash -c "curl -sk $BASE_URL/api/incidents | python3 -m json.tool | grep title | head -5"
pause; hr
say "2) Realizar una copia"
FILE=$(run "$DIR/backup.sh" | tail -1); say "   Copia: $FILE"
run ls -lh /var/backups/servicedesk/
pause; hr
say "3) Simular la pérdida de la información (DROP de las tablas)"
BEFORE=$(cnt)
run runuser -u postgres -- psql -d servicedesk -c "DROP TABLE comments, incidents, users CASCADE;"
T0=$(now)
say "   >>> INSTANTE DEL DESASTRE: $(ts) <<<"
say "   Lo que ve el usuario: GET /api/incidents -> HTTP $(http_code "$BASE_URL/api/incidents")"
run curl -sk "$BASE_URL/api/incidents"; echo
pause; hr
say "4) Restaurar la base de datos"
run "$DIR/restore.sh" "$FILE"
T1=$(now); hr
say "5) Comprobar que el servicio vuelve a mostrar los datos"
AFTER=$(cnt)
say "   Incidencias antes: $BEFORE  después: $AFTER  -> $([[ $BEFORE == "$AFTER" ]] && echo 'DATOS RECUPERADOS' || echo 'DIFERENCIA')"
say "   GET /api/incidents -> HTTP $(http_code "$BASE_URL/api/incidents")"
run bash -c "curl -sk $BASE_URL/api/incidents | python3 -m json.tool | grep title | head -5"
hr
RTO=$((T1 - T0))
say "RTO conseguido: ${RTO}s  (objetivo: ${RTO_OBJ}s)  -> $([[ $RTO -le $RTO_OBJ ]] && echo CUMPLE || echo 'NO CUMPLE')"
say "Nota: en la prueba la detección es inmediata; en un caso real hay que sumar el tiempo de detección (alertas) y de decisión del operador."
say "Evidencia: $EVID"
