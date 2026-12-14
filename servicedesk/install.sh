#!/usr/bin/env bash
# =============================================================================
#  ServiceDesk - instalación completa (Parte 1 + Parte 2) en Ubuntu/Debian
#
#  Uso:   sudo bash install.sh
#  Opcional (variables de entorno):
#     SERVER_IP=1.2.3.4      IP pública de la VM (por defecto, la primera de hostname -I)
#     SKIP_UPGRADE=1         no hacer apt upgrade
#     NTFY_TOPIC=nombre      topic de ntfy para recibir alertas en el móvil
#     NO_NTFY=1              no enviar alertas al móvil
#  Se puede ejecutar varias veces: es idempotente.
# =============================================================================
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive

SRC=$(cd "$(dirname "$(readlink -f "$0")")" && pwd)
SERVER_IP=${SERVER_IP:-$(hostname -I | awk '{print $1}')}
HOSTNAME_NEW=${HOSTNAME_NEW:-servicedesk}
OPT=/opt/servicedesk
ETC=/etc/servicedesk
CRED=/root/servicedesk-credenciales.txt
LOG=/var/log/servicedesk-install.log

c_ok=$'\e[32m'; c_warn=$'\e[33m'; c_err=$'\e[31m'; c_off=$'\e[0m'
step() { echo; echo "${c_ok}==> $*${c_off}"; echo "==> $*" >> "$LOG"; }
warn() { echo "${c_warn}AVISO: $*${c_off}"; echo "AVISO: $*" >> "$LOG"; }
die()  { echo "${c_err}ERROR: $*${c_off}"; exit 1; }
trap 'echo "${c_err}Fallo en la línea $LINENO. Revisa $LOG y pega la salida a quien te ayude.${c_off}"' ERR

[[ $EUID -eq 0 ]] || die "Ejecuta con sudo: sudo bash $0"
[[ -f /etc/debian_version ]] || die "Este instalador es para Ubuntu/Debian"
. /etc/os-release
echo "Instalando ServiceDesk en $PRETTY_NAME, IP $SERVER_IP" | tee -a "$LOG"

# Contraseñas: se generan una vez y se reutilizan en ejecuciones posteriores
mkdir -p "$ETC"; chmod 755 "$ETC"
touch "$CRED"; chmod 600 "$CRED"
getcred() { # getcred CLAVE -> valor existente o nuevo aleatorio
  local v; v=$(grep -E "^$1=" "$CRED" | cut -d= -f2- || true)
  if [[ -z $v ]]; then v=$(openssl rand -base64 18 | tr -dc 'A-Za-z0-9' | head -c 20); echo "$1=$v" >> "$CRED"; fi
  echo "$v"
}

# -----------------------------------------------------------------------------
step "Fase 1 - Preparación de la máquina: actualización del sistema"
apt-get update -qq
[[ ${SKIP_UPGRADE:-0} == 1 ]] || apt-get -y -qq -o Dpkg::Options::=--force-confold upgrade >> "$LOG" 2>&1
apt-get install -y -qq \
  postgresql nginx python3 python3-venv python3-pip ufw fail2ban \
  prometheus prometheus-node-exporter prometheus-alertmanager \
  apache2-utils stress-ng bc zip curl openssl ca-certificates gnupg jq >> "$LOG" 2>&1

step "Hostname"
if [[ $(hostname) != "$HOSTNAME_NEW" ]]; then
  hostnamectl set-hostname "$HOSTNAME_NEW"
  grep -q "127.0.1.1 $HOSTNAME_NEW" /etc/hosts || echo "127.0.1.1 $HOSTNAME_NEW" >> /etc/hosts
fi
hostnamectl | grep -i hostname

step "Usuario de sistema sin privilegios para la aplicación"
id servicedesk &>/dev/null || useradd --system --home "$OPT" --shell /usr/sbin/nologin servicedesk
id servicedesk

# -----------------------------------------------------------------------------
step "Fase 2 - PostgreSQL: base de datos 'servicedesk' y usuario propio"
systemctl enable --now postgresql
DB_PASS=$(getcred DB_PASSWORD)
runuser -u postgres -- psql -q -v ON_ERROR_STOP=1 <<SQL
DO \$\$ BEGIN
  IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'servicedesk') THEN
    CREATE ROLE servicedesk LOGIN PASSWORD '$DB_PASS' NOSUPERUSER NOCREATEDB NOCREATEROLE;
  ELSE
    ALTER ROLE servicedesk PASSWORD '$DB_PASS';
  END IF;
END \$\$;
SQL
runuser -u postgres -- psql -tAc "SELECT 1 FROM pg_database WHERE datname='servicedesk'" | grep -q 1 \
  || runuser -u postgres -- createdb -O servicedesk servicedesk
runuser -u postgres -- psql -q -d servicedesk -c "REVOKE ALL ON DATABASE servicedesk FROM PUBLIC; GRANT CONNECT ON DATABASE servicedesk TO servicedesk;"
PGPASSWORD=$DB_PASS psql -q -h 127.0.0.1 -U servicedesk -d servicedesk -v ON_ERROR_STOP=1 -f "$SRC/app/schema.sql"
# Registro: conexiones y consultas lentas (> 250 ms); solo escucha en localhost
runuser -u postgres -- psql -q <<'SQL'
ALTER SYSTEM SET listen_addresses = 'localhost';
ALTER SYSTEM SET log_connections = 'on';
ALTER SYSTEM SET log_min_duration_statement = '250ms';
ALTER SYSTEM SET log_line_prefix = '%m [%p] %u@%d ';
SQL
systemctl restart postgresql
runuser -u postgres -- psql -d servicedesk -c '\dt'

# -----------------------------------------------------------------------------
step "Fase 3 - API REST (FastAPI) en $OPT"
mkdir -p "$OPT"/{app,scripts,repo}
rm -rf "$OPT/repo/servicedesk"; cp -r "$SRC" "$OPT/repo/servicedesk"
cp "$SRC"/app/*.py "$SRC"/app/requirements.txt "$SRC"/app/schema.sql "$OPT/app/"
cp "$SRC"/scripts/* "$OPT/scripts/"; chmod 755 "$OPT"/scripts/*
[[ -x $OPT/venv/bin/python ]] || python3 -m venv "$OPT/venv"
"$OPT/venv/bin/pip" install -q --upgrade pip >> "$LOG" 2>&1
"$OPT/venv/bin/pip" install -q -r "$OPT/app/requirements.txt" >> "$LOG" 2>&1
chown -R root:root "$OPT"; chmod -R go-w "$OPT"

cat > "$ETC/servicedesk.env" <<EOF
# Variables de entorno de la API (leídas por systemd). Solo legible por root y servicedesk.
DATABASE_URL=postgresql://servicedesk:$DB_PASS@127.0.0.1:5432/servicedesk
LOG_LEVEL=INFO
EOF
chown root:servicedesk "$ETC/servicedesk.env"; chmod 640 "$ETC/servicedesk.env"

step "Fase 8 - systemd: servicedesk-api"
cp "$SRC"/config/systemd/servicedesk-*.{service,timer} /etc/systemd/system/
systemctl daemon-reload
systemctl enable servicedesk-api
systemctl restart servicedesk-api
for _ in $(seq 1 20); do curl -sf http://127.0.0.1:8000/health >/dev/null && break; sleep 1; done
curl -s http://127.0.0.1:8000/health; echo

# -----------------------------------------------------------------------------
step "Fase 5 - Interfaz web"
mkdir -p /var/www/servicedesk /var/www/entrega
cp "$SRC/web/index.html" /var/www/servicedesk/
chmod -R a+rX /var/www/servicedesk

step "Fase 7 - HTTPS: certificado autofirmado para $SERVER_IP"
mkdir -p /etc/nginx/ssl; chmod 700 /etc/nginx/ssl
if [[ ! -f /etc/nginx/ssl/servicedesk.crt ]] || ! openssl x509 -in /etc/nginx/ssl/servicedesk.crt -noout -text | grep -q "IP Address:$SERVER_IP"; then
  openssl req -x509 -nodes -newkey rsa:2048 -days 825 -sha256 \
    -keyout /etc/nginx/ssl/servicedesk.key -out /etc/nginx/ssl/servicedesk.crt \
    -subj "/C=ES/O=ServiceDesk/CN=$SERVER_IP" \
    -addext "subjectAltName=IP:$SERVER_IP,DNS:$HOSTNAME_NEW,DNS:localhost,IP:127.0.0.1" >> "$LOG" 2>&1
fi
chmod 600 /etc/nginx/ssl/servicedesk.key
openssl x509 -in /etc/nginx/ssl/servicedesk.crt -noout -subject -dates

step "Fase 6 - Nginx como reverse proxy"
OPS_PASS=$(getcred OPERADOR_PASSWORD)
htpasswd -bc /etc/nginx/.htpasswd operador "$OPS_PASS" 2>/dev/null
chown root:www-data /etc/nginx/.htpasswd; chmod 640 /etc/nginx/.htpasswd
cp "$SRC/config/nginx/servicedesk.conf" /etc/nginx/sites-available/servicedesk
ln -sf /etc/nginx/sites-available/servicedesk /etc/nginx/sites-enabled/servicedesk
rm -f /etc/nginx/sites-enabled/default
# Compatibilidad: "listen ... http2" está obsoleto en Nginx >= 1.25.1
NGV=$(nginx -v 2>&1 | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')
if dpkg --compare-versions "$NGV" ge 1.25.1; then
  sed -i 's/ ssl http2 default_server;/ ssl default_server;/; /listen 443 ssl default_server;/a\    http2 on;' /etc/nginx/sites-available/servicedesk
fi
grep -q 'server_tokens off' /etc/nginx/nginx.conf || sed -i 's/# server_tokens off;/server_tokens off;/' /etc/nginx/nginx.conf
nginx -t
systemctl enable nginx; systemctl reload nginx || systemctl restart nginx

# -----------------------------------------------------------------------------
step "Parte 2 - Node Exporter, Prometheus y Alertmanager (solo en 127.0.0.1)"
mkdir -p /var/lib/prometheus/node-exporter /etc/prometheus/rules
cat > /etc/default/prometheus-node-exporter <<'EOF'
ARGS="--web.listen-address=127.0.0.1:9100 --collector.textfile.directory=/var/lib/prometheus/node-exporter --collector.systemd --collector.systemd.unit-include=(servicedesk.*|postgresql.*|nginx|prometheus.*|grafana-server)\\.service"
EOF
cat > /etc/default/prometheus <<EOF
ARGS="--web.listen-address=127.0.0.1:9090 --web.external-url=https://$SERVER_IP/prometheus/ --web.route-prefix=/ --storage.tsdb.retention.time=15d"
EOF
cat > /etc/default/prometheus-alertmanager <<EOF
ARGS="--web.listen-address=127.0.0.1:9093 --web.external-url=https://$SERVER_IP/alertmanager/ --web.route-prefix=/ --cluster.listen-address="
EOF
cp "$SRC/config/prometheus/prometheus.yml" /etc/prometheus/prometheus.yml
cp "$SRC"/config/prometheus/rules/*.yml /etc/prometheus/rules/
cp "$SRC/config/alertmanager/alertmanager.yml" /etc/prometheus/alertmanager.yml
promtool check config /etc/prometheus/prometheus.yml
amtool check-config /etc/prometheus/alertmanager.yml | head -1
for s in prometheus-node-exporter prometheus prometheus-alertmanager; do systemctl enable "$s" >/dev/null 2>&1; systemctl restart "$s"; done

step "Receptor de alertas (webhook -> log + móvil con ntfy)"
if [[ ${NO_NTFY:-0} == 1 ]]; then TOPIC=""; else TOPIC=${NTFY_TOPIC:-$(grep -E '^NTFY_TOPIC=' "$CRED" | cut -d= -f2- || true)}; fi
if [[ -z $TOPIC && ${NO_NTFY:-0} != 1 ]]; then TOPIC="servicedesk-$(openssl rand -hex 6)"; fi
sed -i '/^NTFY_TOPIC=/d' "$CRED"; [[ -n $TOPIC ]] && echo "NTFY_TOPIC=$TOPIC" >> "$CRED"
printf 'NTFY_TOPIC=%s\nNTFY_SERVER=https://ntfy.sh\n' "$TOPIC" > "$ETC/notifier.env"; chmod 644 "$ETC/notifier.env"
systemctl enable servicedesk-notifier >/dev/null 2>&1; systemctl restart servicedesk-notifier

# -----------------------------------------------------------------------------
step "Grafana"
GRAFANA_OK=1
if ! dpkg -s grafana &>/dev/null; then
  mkdir -p /etc/apt/keyrings
  if curl -fsSL https://apt.grafana.com/gpg.key | gpg --dearmor --yes -o /etc/apt/keyrings/grafana.gpg; then
    echo "deb [signed-by=/etc/apt/keyrings/grafana.gpg] https://apt.grafana.com stable main" > /etc/apt/sources.list.d/grafana.list
    apt-get update -qq && apt-get install -y -qq grafana >> "$LOG" 2>&1 || GRAFANA_OK=0
  else GRAFANA_OK=0; fi
fi
if [[ $GRAFANA_OK == 1 ]]; then
  GF_PASS=$(getcred GRAFANA_ADMIN_PASSWORD)
  mkdir -p /etc/systemd/system/grafana-server.service.d /var/lib/grafana/dashboards/servicedesk
  cat > /etc/systemd/system/grafana-server.service.d/servicedesk.conf <<EOF
[Service]
Environment=GF_SERVER_HTTP_ADDR=127.0.0.1
Environment=GF_SERVER_DOMAIN=$SERVER_IP
Environment=GF_SERVER_ROOT_URL=https://$SERVER_IP/grafana/
Environment=GF_SERVER_SERVE_FROM_SUB_PATH=true
Environment=GF_SECURITY_ADMIN_PASSWORD=$GF_PASS
Environment=GF_USERS_ALLOW_SIGN_UP=false
Environment=GF_ANALYTICS_REPORTING_ENABLED=false
Environment=GF_ANALYTICS_CHECK_FOR_UPDATES=false
Environment=GF_DASHBOARDS_DEFAULT_HOME_DASHBOARD_PATH=/var/lib/grafana/dashboards/servicedesk/servicedesk.json
EOF
  chmod 600 /etc/systemd/system/grafana-server.service.d/servicedesk.conf
  cp "$SRC"/config/grafana/provisioning/datasources/*.yml /etc/grafana/provisioning/datasources/
  cp "$SRC"/config/grafana/provisioning/dashboards/*.yml /etc/grafana/provisioning/dashboards/
  cp "$SRC"/config/grafana/dashboards/*.json /var/lib/grafana/dashboards/servicedesk/
  chown -R grafana:grafana /var/lib/grafana/dashboards
  systemctl daemon-reload; systemctl enable grafana-server >/dev/null 2>&1; systemctl restart grafana-server
  for _ in $(seq 1 60); do curl -sf http://127.0.0.1:3000/api/health >/dev/null && break; sleep 2; done
  # Por si la base de datos de Grafana ya existía con otra contraseña
  (cd /usr/share/grafana && runuser -u grafana -- grafana cli --homepath /usr/share/grafana --config /etc/grafana/grafana.ini admin reset-admin-password "$GF_PASS" \
    || runuser -u grafana -- grafana-cli --homepath /usr/share/grafana --config /etc/grafana/grafana.ini admin reset-admin-password "$GF_PASS") >> "$LOG" 2>&1 || true
else
  warn "No se pudo instalar Grafana (¿sin acceso a apt.grafana.com?). El resto funciona."
fi

# -----------------------------------------------------------------------------
step "Fase 11 (P2) - Copias de seguridad automáticas"
mkdir -p /var/backups/servicedesk; chmod 700 /var/backups/servicedesk
systemctl enable --now servicedesk-backup.timer
"$OPT/scripts/backup.sh"
systemctl list-timers servicedesk-backup.timer --no-pager | head -3

# -----------------------------------------------------------------------------
step "Fase 10 - Seguridad: firewall, SSH, fail2ban, servicios innecesarios"
ufw --force reset >/dev/null
ufw default deny incoming
ufw default allow outgoing
ufw allow 22/tcp  comment 'SSH administracion'
ufw allow 80/tcp  comment 'HTTP -> redireccion a HTTPS'
ufw allow 443/tcp comment 'HTTPS ServiceDesk'
ufw --force enable
ufw status verbose

cat > /etc/ssh/sshd_config.d/servicedesk.conf <<'EOF'
# Endurecimiento SSH (ServiceDesk)
PermitRootLogin no
MaxAuthTries 4
LoginGraceTime 30
X11Forwarding no
AllowTcpForwarding yes
ClientAliveInterval 300
ClientAliveCountMax 2
EOF
if sshd -t 2>>"$LOG"; then systemctl reload ssh 2>/dev/null || systemctl reload sshd 2>/dev/null || true
else rm -f /etc/ssh/sshd_config.d/servicedesk.conf; warn "Configuración SSH no válida; se deja la original"; fi

cat > /etc/fail2ban/jail.d/servicedesk.local <<'EOF'
[sshd]
enabled  = true
maxretry = 6
findtime = 10m
bantime  = 15m
EOF
systemctl enable fail2ban >/dev/null 2>&1; systemctl restart fail2ban || warn "fail2ban no arrancó"

for s in cups cups-browsed avahi-daemon bluetooth ModemManager postfix rpcbind; do
  if systemctl list-unit-files "$s.service" 2>/dev/null | grep -q "$s.service"; then
    systemctl disable --now "$s" >/dev/null 2>&1 && echo "Deshabilitado servicio innecesario: $s"
  fi
done

# -----------------------------------------------------------------------------
step "Atajos de comandos"
for pair in healthcheck:sd-health pruebas_parte1:sd-pruebas loadtest:sd-carga incidente:sd-incidente \
            prueba_recuperacion:sd-recuperacion despues_reinicio:sd-reinicio backup:sd-backup \
            restore:sd-restore recoger_evidencias:sd-evidencias; do
  ln -sf "$OPT/scripts/${pair%%:*}.sh" "/usr/local/bin/${pair##*:}"
done
ls -l /usr/local/bin/sd-*

step "Comprobación final"
sleep 20
"$OPT/scripts/healthcheck.sh" || warn "Alguna comprobación ha fallado (si es solo 'alertas activas' o un target recién arrancado, espera 1 minuto y ejecuta: sudo sd-health)"

cat <<EOF

${c_ok}=====================================================================
  ServiceDesk instalado
=====================================================================${c_off}
  Web:            https://$SERVER_IP/
  API (Swagger):  https://$SERVER_IP/docs
  Health:         https://$SERVER_IP/health
  Grafana:        https://$SERVER_IP/grafana/      usuario: admin
  Prometheus:     https://$SERVER_IP/prometheus/   usuario: operador
  Alertmanager:   https://$SERVER_IP/alertmanager/ usuario: operador
  Entrega (zip):  https://$SERVER_IP/entrega/      usuario: operador

  Contraseñas:    sudo cat $CRED
  Alertas móvil:  instala la app "ntfy" y suscríbete al topic: ${TOPIC:-<desactivado>}

  Comandos:  sudo sd-health | sd-pruebas | sd-carga | sd-incidente 1..4
             sd-recuperacion | sd-reinicio | sd-backup | sd-restore | sd-evidencias
  (El certificado es autofirmado: el navegador mostrará un aviso, es normal.)
EOF
