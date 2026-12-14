#!/usr/bin/env python3
"""Receptor webhook de Alertmanager para ServiceDesk.

- Escucha en 127.0.0.1:9095/alert (solo local).
- Registra cada notificación en /var/log/servicedesk-alerts/alerts.log (evidencia).
- Si NTFY_TOPIC está definido, reenvía la alerta al móvil mediante ntfy
  (app gratuita para Android/iOS: suscribirse al mismo topic).
Solo usa la librería estándar de Python.
"""
import json
import os
import sys
import urllib.request
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, HTTPServer

LOG_DIR = os.environ.get("LOGS_DIRECTORY", "/var/log/servicedesk-alerts")
LOG_FILE = os.path.join(LOG_DIR, "alerts.log")
NTFY_SERVER = os.environ.get("NTFY_SERVER", "https://ntfy.sh").rstrip("/")
NTFY_TOPIC = os.environ.get("NTFY_TOPIC", "").strip()
PORT = int(os.environ.get("NOTIFIER_PORT", "9095"))


def log(line: str) -> None:
    stamp = datetime.now(timezone.utc).astimezone().isoformat(timespec="seconds")
    msg = f"{stamp} {line}"
    print(msg, flush=True)
    try:
        with open(LOG_FILE, "a", encoding="utf-8") as fh:
            fh.write(msg + "\n")
    except OSError as exc:
        print(f"no se puede escribir {LOG_FILE}: {exc}", file=sys.stderr, flush=True)


def push_mobile(title: str, body: str, severity: str, resolved: bool) -> None:
    if not NTFY_TOPIC:
        return
    priority = "default" if resolved else ("urgent" if severity == "critical" else "high")
    tags = "white_check_mark" if resolved else ("rotating_light" if severity == "critical" else "warning")
    req = urllib.request.Request(
        f"{NTFY_SERVER}/{NTFY_TOPIC}", data=body.encode("utf-8"), method="POST",
        headers={"Title": title.encode("utf-8").decode("latin-1", "ignore"),
                 "Priority": priority, "Tags": tags})
    try:
        with urllib.request.urlopen(req, timeout=5) as resp:
            log(f"PUSH ntfy enviado ({resp.status}) -> {title}")
    except Exception as exc:  # noqa: BLE001 - no debe tumbar el receptor
        log(f"PUSH ntfy FALLIDO: {exc}")


class Handler(BaseHTTPRequestHandler):
    def do_POST(self):  # noqa: N802
        if self.path != "/alert":
            self.send_error(404)
            return
        length = int(self.headers.get("Content-Length", 0))
        try:
            payload = json.loads(self.rfile.read(length) or b"{}")
        except json.JSONDecodeError:
            self.send_error(400)
            return
        for alert in payload.get("alerts", []):
            st = alert.get("status", "?").upper()
            labels = alert.get("labels", {})
            ann = alert.get("annotations", {})
            name = labels.get("alertname", "?")
            sev = labels.get("severity", "none")
            log(f"ALERTA {st} name={name} severity={sev} startsAt={alert.get('startsAt')} "
                f"summary=\"{ann.get('summary', '')}\"")
            resolved = st == "RESOLVED"
            title = f"[{'RESUELTA' if resolved else sev.upper()}] {name}"
            push_mobile(title, ann.get("description") or ann.get("summary", ""), sev, resolved)
        self.send_response(200)
        self.end_headers()
        self.wfile.write(b"ok")

    def do_GET(self):  # noqa: N802 - comprobación simple de vida
        self.send_response(200)
        self.end_headers()
        self.wfile.write(b"servicedesk-notifier ok\n")

    def log_message(self, *args):  # silencia el log por defecto de http.server
        pass


if __name__ == "__main__":
    os.makedirs(LOG_DIR, exist_ok=True)
    log(f"Notifier escuchando en 127.0.0.1:{PORT} (ntfy: {'activado' if NTFY_TOPIC else 'desactivado'})")
    HTTPServer(("127.0.0.1", PORT), Handler).serve_forever()
