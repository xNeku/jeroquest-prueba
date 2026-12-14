"""ServiceDesk API - servicio de gestión de incidencias.

API REST (FastAPI) que persiste en PostgreSQL. Expone además:
  /health   -> comprobación de estado (API + base de datos)
  /metrics  -> métricas en formato Prometheus
  /docs     -> documentación Swagger (OpenAPI) generada automáticamente
"""
import logging
import os
import sys
import time
from contextlib import asynccontextmanager, contextmanager
from datetime import datetime
from enum import Enum
from typing import Optional

import psycopg
from psycopg.rows import dict_row
from fastapi import FastAPI, HTTPException, Request, Response, status
from fastapi.responses import JSONResponse
from pydantic import BaseModel, Field
from prometheus_client import (CONTENT_TYPE_LATEST, Counter, Gauge, Histogram,
                               generate_latest)

APP_VERSION = "1.0.0"
DATABASE_URL = os.environ.get(
    "DATABASE_URL", "postgresql://servicedesk:servicedesk@127.0.0.1:5432/servicedesk")

# ---------------------------------------------------------------- logging
logging.basicConfig(
    stream=sys.stdout,
    level=os.environ.get("LOG_LEVEL", "INFO"),
    format="%(asctime)s %(levelname)s [%(name)s] %(message)s",
)
log = logging.getLogger("servicedesk")

# ---------------------------------------------------------------- métricas
REQUESTS = Counter(
    "servicedesk_http_requests_total", "Peticiones HTTP recibidas",
    ["method", "path", "status"])
LATENCY = Histogram(
    "servicedesk_http_request_duration_seconds", "Tiempo de respuesta HTTP",
    ["method", "path"],
    buckets=(0.005, 0.01, 0.025, 0.05, 0.1, 0.25, 0.5, 1, 2.5, 5, 10))
IN_PROGRESS = Gauge(
    "servicedesk_http_requests_in_progress", "Peticiones en curso")
DB_ERRORS = Counter(
    "servicedesk_db_errors_total", "Errores al acceder a la base de datos")
DB_UP = Gauge(
    "servicedesk_db_up", "1 si la base de datos responde, 0 si no")
APP_UP = Gauge(
    "servicedesk_app_up", "1 mientras la aplicación está en ejecución")
APP_INFO = Gauge(
    "servicedesk_app_info", "Información de la aplicación", ["version"])
START_TIME = Gauge(
    "servicedesk_app_start_time_seconds", "Instante de arranque (epoch)")
INCIDENTS = Gauge(
    "servicedesk_incidents", "Incidencias almacenadas por estado", ["status"])

APP_UP.set(1)
APP_INFO.labels(version=APP_VERSION).set(1)
STARTED_AT = time.time()
START_TIME.set(STARTED_AT)


# ---------------------------------------------------------------- BD
@contextmanager
def db():
    """Abre una conexión a PostgreSQL para la petición actual."""
    try:
        conn = psycopg.connect(DATABASE_URL, row_factory=dict_row, connect_timeout=3)
    except psycopg.OperationalError as exc:
        DB_ERRORS.inc()
        log.error("No se puede conectar con PostgreSQL: %s", str(exc).strip())
        raise HTTPException(status.HTTP_503_SERVICE_UNAVAILABLE,
                            "Base de datos no disponible") from exc
    try:
        with conn:
            yield conn
    except psycopg.Error as exc:
        DB_ERRORS.inc()
        log.error("Error de base de datos: %s", str(exc).strip())
        raise HTTPException(status.HTTP_500_INTERNAL_SERVER_ERROR,
                            "Error de base de datos") from exc
    finally:
        conn.close()


def db_ping() -> tuple[bool, Optional[str]]:
    try:
        with psycopg.connect(DATABASE_URL, connect_timeout=2) as conn:
            conn.execute("SELECT 1")
        DB_UP.set(1)
        return True, None
    except psycopg.Error as exc:
        DB_UP.set(0)
        return False, str(exc).strip().splitlines()[0] if str(exc).strip() else "error"


# ---------------------------------------------------------------- modelos
class Priority(str, Enum):
    low = "low"
    medium = "medium"
    high = "high"
    critical = "critical"


class Status(str, Enum):
    open = "open"
    in_progress = "in_progress"
    resolved = "resolved"
    closed = "closed"


class UserIn(BaseModel):
    name: str = Field(..., min_length=1, max_length=100, examples=["Ana García"])
    email: str = Field(..., pattern=r"^[^@\s]+@[^@\s]+\.[^@\s]+$",
                       examples=["ana@example.com"])


class User(UserIn):
    id: int


class IncidentIn(BaseModel):
    title: str = Field(..., min_length=1, max_length=200,
                       examples=["La impresora de la 2ª planta no imprime"])
    description: str = Field("", max_length=5000, examples=["Da error de papel atascado"])
    priority: Priority = Priority.medium
    status: Status = Status.open


class IncidentUpdate(BaseModel):
    title: Optional[str] = Field(None, min_length=1, max_length=200)
    description: Optional[str] = Field(None, max_length=5000)
    priority: Optional[Priority] = None
    status: Optional[Status] = None


class Incident(BaseModel):
    id: int
    title: str
    description: str
    priority: Priority
    status: Status
    created_at: datetime
    updated_at: datetime


class CommentIn(BaseModel):
    user_id: int = Field(..., examples=[1])
    comment: str = Field(..., min_length=1, max_length=5000,
                         examples=["Revisado, se cambia el tóner"])


class Comment(CommentIn):
    id: int
    incident_id: int
    created_at: datetime
    user_name: Optional[str] = None


# ---------------------------------------------------------------- app
@asynccontextmanager
async def lifespan(_app):
    ok, err = db_ping()
    log.info("ServiceDesk API %s iniciada. Base de datos: %s", APP_VERSION,
             "ok" if ok else f"NO DISPONIBLE ({err})")
    yield
    log.info("ServiceDesk API detenida")


app = FastAPI(
    lifespan=lifespan,
    title="ServiceDesk API",
    version=APP_VERSION,
    description=(
        "API REST del servicio **ServiceDesk** de gestión de incidencias.\n\n"
        "Todas las rutas de negocio cuelgan de `/api`. Códigos HTTP utilizados: "
        "`200` OK, `201` creado, `204` eliminado sin contenido, `404` no existe, "
        "`422` datos de entrada no válidos, `500` error interno, "
        "`503` base de datos no disponible."),
    openapi_tags=[
        {"name": "incidents", "description": "Gestión de incidencias"},
        {"name": "comments", "description": "Comentarios de una incidencia"},
        {"name": "users", "description": "Usuarios"},
        {"name": "operation", "description": "Salud y métricas"},
    ],
)


@app.middleware("http")
async def metrics_middleware(request: Request, call_next):
    start = time.perf_counter()
    IN_PROGRESS.inc()
    code = 500
    try:
        response = await call_next(request)
        code = response.status_code
        return response
    finally:
        IN_PROGRESS.dec()
        elapsed = time.perf_counter() - start
        route = request.scope.get("route")
        path = route.path if route is not None else "unmatched"
        if path != "/metrics":
            REQUESTS.labels(request.method, path, str(code)).inc()
            LATENCY.labels(request.method, path).observe(elapsed)
        if path == "/metrics":
            pass
        elif code >= 500:
            log.error("%s %s -> %s (%.1f ms)", request.method, request.url.path, code, elapsed * 1000)
        elif code >= 400:
            log.warning("%s %s -> %s (%.1f ms)", request.method, request.url.path, code, elapsed * 1000)
        else:
            log.info("%s %s -> %s (%.1f ms)", request.method, request.url.path, code, elapsed * 1000)


# ---------------------------------------------------------------- operación
@app.get("/health", tags=["operation"],
         responses={503: {"description": "Algún componente no está disponible"}})
def health():
    """Comprueba que la API funciona y que la base de datos responde."""
    ok, err = db_ping()
    body = {
        "status": "ok" if ok else "degraded",
        "api": "ok",
        "database": "ok" if ok else "error",
        "version": APP_VERSION,
        "uptime_seconds": round(time.time() - STARTED_AT, 1),
    }
    if not ok:
        body["database_error"] = err
        return JSONResponse(body, status_code=503)
    return body


@app.get("/metrics", tags=["operation"], include_in_schema=True)
def metrics():
    """Métricas en formato Prometheus (solo accesible desde la propia máquina)."""
    ok, _ = db_ping()
    if ok:
        try:
            with psycopg.connect(DATABASE_URL, connect_timeout=2) as conn:
                rows = conn.execute(
                    "SELECT status, count(*) FROM incidents GROUP BY status").fetchall()
            counts = {s.value: 0 for s in Status}
            counts.update({r[0]: r[1] for r in rows})
            for st, n in counts.items():
                INCIDENTS.labels(st).set(n)
        except psycopg.Error:
            pass
    return Response(generate_latest(), media_type=CONTENT_TYPE_LATEST)


# ---------------------------------------------------------------- usuarios
@app.get("/api/users", response_model=list[User], tags=["users"])
def list_users():
    with db() as conn:
        return conn.execute("SELECT id, name, email FROM users ORDER BY id").fetchall()


@app.post("/api/users", response_model=User, status_code=201, tags=["users"])
def create_user(user: UserIn):
    with db() as conn:
        try:
            return conn.execute(
                "INSERT INTO users (name, email) VALUES (%s, %s) RETURNING id, name, email",
                (user.name, user.email)).fetchone()
        except psycopg.errors.UniqueViolation:
            raise HTTPException(409, "Ya existe un usuario con ese email")


# ---------------------------------------------------------------- incidencias
INC_COLS = "id, title, description, priority, status, created_at, updated_at"


@app.get("/api/incidents", response_model=list[Incident], tags=["incidents"])
def list_incidents(status_filter: Optional[Status] = None, priority: Optional[Priority] = None):
    """Lista las incidencias. Filtros opcionales: `status_filter` y `priority`."""
    sql = f"SELECT {INC_COLS} FROM incidents WHERE TRUE"
    params: list = []
    if status_filter:
        sql += " AND status = %s"
        params.append(status_filter.value)
    if priority:
        sql += " AND priority = %s"
        params.append(priority.value)
    sql += " ORDER BY id DESC"
    with db() as conn:
        return conn.execute(sql, params).fetchall()


@app.get("/api/incidents/{incident_id}", response_model=Incident, tags=["incidents"],
         responses={404: {"description": "La incidencia no existe"}})
def get_incident(incident_id: int):
    with db() as conn:
        row = conn.execute(f"SELECT {INC_COLS} FROM incidents WHERE id = %s",
                           (incident_id,)).fetchone()
    if not row:
        raise HTTPException(404, "Incidencia no encontrada")
    return row


@app.post("/api/incidents", response_model=Incident, status_code=201, tags=["incidents"])
def create_incident(inc: IncidentIn):
    with db() as conn:
        row = conn.execute(
            f"INSERT INTO incidents (title, description, priority, status) "
            f"VALUES (%s, %s, %s, %s) RETURNING {INC_COLS}",
            (inc.title, inc.description, inc.priority.value, inc.status.value)).fetchone()
    log.info("Incidencia %s creada", row["id"])
    return row


@app.put("/api/incidents/{incident_id}", response_model=Incident, tags=["incidents"],
         responses={404: {"description": "La incidencia no existe"}})
def update_incident(incident_id: int, inc: IncidentUpdate):
    """Modifica una incidencia. Solo se cambian los campos enviados."""
    fields = {k: (v.value if isinstance(v, Enum) else v)
              for k, v in inc.model_dump(exclude_unset=True).items() if v is not None}
    with db() as conn:
        if fields:
            sets = ", ".join(f"{k} = %s" for k in fields) + ", updated_at = now()"
            row = conn.execute(
                f"UPDATE incidents SET {sets} WHERE id = %s RETURNING {INC_COLS}",
                (*fields.values(), incident_id)).fetchone()
        else:
            row = conn.execute(f"SELECT {INC_COLS} FROM incidents WHERE id = %s",
                               (incident_id,)).fetchone()
    if not row:
        raise HTTPException(404, "Incidencia no encontrada")
    return row


@app.delete("/api/incidents/{incident_id}", status_code=204, tags=["incidents"],
            responses={404: {"description": "La incidencia no existe"}})
def delete_incident(incident_id: int):
    with db() as conn:
        cur = conn.execute("DELETE FROM incidents WHERE id = %s", (incident_id,))
        if cur.rowcount == 0:
            raise HTTPException(404, "Incidencia no encontrada")
    log.info("Incidencia %s eliminada", incident_id)
    return Response(status_code=204)


# ---------------------------------------------------------------- comentarios
@app.get("/api/incidents/{incident_id}/comments", response_model=list[Comment],
         tags=["comments"])
def list_comments(incident_id: int):
    with db() as conn:
        if not conn.execute("SELECT 1 FROM incidents WHERE id = %s", (incident_id,)).fetchone():
            raise HTTPException(404, "Incidencia no encontrada")
        return conn.execute(
            "SELECT c.id, c.incident_id, c.user_id, c.comment, c.created_at, u.name AS user_name "
            "FROM comments c JOIN users u ON u.id = c.user_id "
            "WHERE c.incident_id = %s ORDER BY c.id", (incident_id,)).fetchall()


@app.post("/api/incidents/{incident_id}/comments", response_model=Comment,
          status_code=201, tags=["comments"])
def add_comment(incident_id: int, c: CommentIn):
    with db() as conn:
        if not conn.execute("SELECT 1 FROM incidents WHERE id = %s", (incident_id,)).fetchone():
            raise HTTPException(404, "Incidencia no encontrada")
        if not conn.execute("SELECT 1 FROM users WHERE id = %s", (c.user_id,)).fetchone():
            raise HTTPException(404, "Usuario no encontrado")
        row = conn.execute(
            "INSERT INTO comments (incident_id, user_id, comment) VALUES (%s, %s, %s) "
            "RETURNING id, incident_id, user_id, comment, created_at",
            (incident_id, c.user_id, c.comment)).fetchone()
        conn.execute("UPDATE incidents SET updated_at = now() WHERE id = %s", (incident_id,))
    return row
