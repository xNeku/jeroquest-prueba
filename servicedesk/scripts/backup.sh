#!/usr/bin/env bash
# Copia de seguridad de la base de datos "servicedesk".
#   Qué:     volcado lógico completo (esquema + datos) con pg_dump en formato custom (-Fc, comprimido)
#   Cuándo:  cada 6 horas mediante servicedesk-backup.timer (y manualmente con este script)
#   Dónde:   /var/backups/servicedesk  (root:root, permisos 700)
#   Cuántas: se conservan las últimas KEEP copias (por defecto 28 = 7 días)
#   Verif.:  pg_restore --list debe leer el fichero + suma SHA-256 guardada junto a la copia
set -euo pipefail
BACKUP_DIR=${BACKUP_DIR:-/var/backups/servicedesk}
KEEP=${KEEP:-28}
DB=servicedesk
TEXTFILE_DIR=/var/lib/prometheus/node-exporter
STAMP=$(date +%Y%m%d-%H%M%S)
FILE="$BACKUP_DIR/servicedesk-$STAMP.dump"

log() { echo "[$(date '+%F %T')] $*"; logger -t servicedesk-backup "$*" || true; }

mkdir -p "$BACKUP_DIR"; chmod 700 "$BACKUP_DIR"
T0=$(date +%s.%N)
log "Inicio de copia de $DB -> $FILE"

# pg_dump se ejecuta como el usuario postgres (autenticación peer, sin contraseña en disco)
runuser -u postgres -- pg_dump -Fc "$DB" > "$FILE.tmp"
mv "$FILE.tmp" "$FILE"

# Verificación: el fichero debe poder leerse por pg_restore y contener las 3 tablas
TOC=$(pg_restore --list "$FILE")
for t in users incidents comments; do
  grep -q "TABLE DATA public $t " <<<"$TOC" || { log "ERROR: la copia no contiene la tabla $t"; exit 1; }
done
sha256sum "$FILE" > "$FILE.sha256"

SIZE=$(stat -c %s "$FILE")
DUR=$(printf "%.3f" "$(echo "$(date +%s.%N) - $T0" | bc)")
log "Copia correcta: $(basename "$FILE") (${SIZE} bytes, ${DUR}s)"

# Rotación: conservar solo las KEEP más recientes
ls -1t "$BACKUP_DIR"/servicedesk-*.dump 2>/dev/null | tail -n +$((KEEP + 1)) | while read -r old; do
  rm -f "$old" "$old.sha256"; log "Rotación: eliminada $(basename "$old")"
done

# Métricas para Prometheus (textfile collector de node_exporter)
if [[ -d $TEXTFILE_DIR ]]; then
  cat > "$TEXTFILE_DIR/servicedesk_backup.prom.$$" <<EOF
# HELP servicedesk_backup_last_success_timestamp_seconds Fecha de la última copia correcta
# TYPE servicedesk_backup_last_success_timestamp_seconds gauge
servicedesk_backup_last_success_timestamp_seconds $(date +%s)
# HELP servicedesk_backup_last_size_bytes Tamaño de la última copia
# TYPE servicedesk_backup_last_size_bytes gauge
servicedesk_backup_last_size_bytes $SIZE
# HELP servicedesk_backup_last_duration_seconds Duración de la última copia
# TYPE servicedesk_backup_last_duration_seconds gauge
servicedesk_backup_last_duration_seconds $DUR
# HELP servicedesk_backup_count Copias conservadas
# TYPE servicedesk_backup_count gauge
servicedesk_backup_count $(ls -1 "$BACKUP_DIR"/servicedesk-*.dump | wc -l)
EOF
  chmod 644 "$TEXTFILE_DIR/servicedesk_backup.prom.$$"
  mv "$TEXTFILE_DIR/servicedesk_backup.prom.$$" "$TEXTFILE_DIR/servicedesk_backup.prom"
fi
echo "$FILE"
