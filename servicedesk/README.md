# ServiceDesk – Práctica individual Ingeniería de Servicios 2026/27

Todo el despliegue (Parte 1 y Parte 2) se hace con **un único script**: `install.sh`.

```
servicedesk/
├── install.sh                 # instalación completa e idempotente
├── app/                       # API REST (FastAPI) + esquema SQL
├── web/index.html             # interfaz web (solo habla con la API)
├── config/
│   ├── nginx/                 # reverse proxy + HTTPS
│   ├── systemd/               # servicedesk-api, backup (.service + .timer), notifier
│   ├── prometheus/            # prometheus.yml + reglas de alerta
│   ├── alertmanager/          # rutas y receptor webhook
│   └── grafana/               # datasource + dashboard aprovisionados
├── scripts/                   # backup, restore, healthcheck, pruebas, carga, incidentes...
└── docs/                      # memorias, ficha de operación y guion de los vídeos
```

---

## Pasos (desde la tablet Android)

### 1. Conectarse a la VM
1. Si no estás en la universidad, conéctate antes a la **VPN de Uniovi** (app FortiClient o la que indique el enlace del profesor).
2. Instala **Termux** (desde F-Droid o Play Store) y ejecuta:
   ```bash
   pkg install openssh
   ssh uoXXXXXX@156.35.165.22
   ```
   La primera vez te pedirá cambiar la contraseña (la actual es `uoXXXXXX`). Después vuelve a conectar.

### 2. Instalar todo (un comando)
```bash
sudo apt-get install -y git
git clone -b claude/funny-fermat-zq4471 https://github.com/xNeku/jeroquest-prueba.git
sudo SERVER_IP=156.35.165.22 bash jeroquest-prueba/servicedesk/install.sh
```
> Si el repo es privado, GitHub pedirá usuario y **token** (no la contraseña):
> GitHub → Settings → Developer settings → Personal access tokens → *Fine-grained* → acceso de solo lectura a este repo.

Tarda unos 5–10 min. Al final muestra las URLs. Las contraseñas están en:
```bash
sudo cat /root/servicedesk-credenciales.txt
```

### 3. Alertas en el móvil (opcional, suma en “mejoras”)
Instala la app **ntfy** y suscríbete al topic que muestra el instalador (`servicedesk-xxxxxxxxxxxx`).

### 4. Generar las evidencias (cada comando deja un log en `/var/log/servicedesk/evidencias/`)
| Comando | Qué hace | Fase |
|---|---|---|
| `sudo sd-health` | Estado de todo el servicio | – |
| `sudo sd-pruebas` | Pruebas funcionales, integración, recuperación y seguridad | P1 F11 |
| `sudo sd-carga` | Prueba de carga escalonada (~3 min) | P2 F9–10 |
| `sudo sd-recuperacion` | Backup → borrado → restauración + RTO | P2 F12–13 |
| `sudo sd-incidente 1` | API caída | P2 F14 |
| `sudo sd-incidente 2` | Base de datos parada | P2 F14 |
| `sudo sd-incidente 3` | CPU alta (~5 min) | P2 F14 |
| `sudo sd-incidente 4` | Disco casi lleno | P2 F14 |
| `sudo reboot` y luego `sudo sd-reinicio` | Todo arranca solo | P1 F11 / P2 F15 |
| `sudo sd-evidencias` | Crea un zip con todo, descargable en `https://IP/entrega/` | Entrega |

Con `PAUSE=1` delante (`sudo PAUSE=1 sd-incidente 1`) el script se detiene en cada paso; viene bien para grabar el vídeo.

### 5. En el Mac
- Abre `https://156.35.165.22/` (acepta el aviso del certificado autofirmado), `/docs` y `/grafana/` y haz las capturas.
- Descarga el zip de `https://156.35.165.22/entrega/`.
- Graba los vídeos siguiendo `docs/guion_videos.md`.
