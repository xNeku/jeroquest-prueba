#!/usr/bin/env bash
# Restaura la base de datos "servicedesk" a partir de una copia.
#   Uso: sudo restore.sh [fichero.dump]     (sin argumento: la copia más reciente)
set -euo pipefail
BACKUP_DIR=${BACKUP_DIR:-/var/backups/servicedesk}
DB=servicedesk
FILE=${1:-$(ls -1t "$BACKUP_DIR"/servicedesk-*.dump 2>/dev/null | head -1)}
[[ -n "$FILE" && -f "$FILE" ]] || { echo "No hay copia que restaurar"; exit 1; }

log() { echo "[$(date '+%F %T')] $*"; logger -t servicedesk-restore "$*" || true; }
T0=$(date +%s.%N)
log "Restaurando desde $FILE"

# 1. Verificar integridad de la copia antes de tocar nada
if [[ -f "$FILE.sha256" ]]; then
  sha256sum -c --quiet "$FILE.sha256" && log "Suma SHA-256 correcta"
fi
pg_restore --list "$FILE" > /dev/null && log "Formato de la copia correcto"

# 2. Parar la API para que nadie escriba durante la restauración
systemctl stop servicedesk-api && log "API detenida"

# 3. Recrear la base de datos vacía y restaurar
runuser -u postgres -- psql -q -v ON_ERROR_STOP=1 <<SQL
SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE datname = '$DB' AND pid <> pg_backend_pid();
DROP DATABASE IF EXISTS $DB;
CREATE DATABASE $DB OWNER servicedesk;
REVOKE ALL ON DATABASE $DB FROM PUBLIC;
GRANT CONNECT ON DATABASE $DB TO servicedesk;
SQL
runuser -u postgres -- pg_restore --no-owner --role=servicedesk -d "$DB" < "$FILE"
log "Datos restaurados"

# 4. Arrancar la API y comprobar /health
systemctl start servicedesk-api
for _ in $(seq 1 30); do
  if curl -sf --max-time 2 http://127.0.0.1:8000/health > /dev/null; then break; fi
  sleep 1
done
curl -s http://127.0.0.1:8000/health; echo
N=$(runuser -u postgres -- psql -tA -d "$DB" -c "SELECT count(*) FROM incidents")
DUR=$(printf "%.3f" "$(echo "$(date +%s.%N) - $T0" | bc)")
log "Restauración completada en ${DUR}s. Incidencias en la BD: $N"
