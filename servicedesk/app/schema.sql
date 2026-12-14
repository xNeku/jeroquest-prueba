-- Esquema de la base de datos "servicedesk"
-- Se ejecuta con el usuario propietario "servicedesk" (no con postgres).

CREATE TABLE IF NOT EXISTS users (
    id          SERIAL PRIMARY KEY,
    name        VARCHAR(100) NOT NULL,
    email       VARCHAR(255) NOT NULL UNIQUE
);

CREATE TABLE IF NOT EXISTS incidents (
    id          SERIAL PRIMARY KEY,
    title       VARCHAR(200) NOT NULL,
    description TEXT         NOT NULL DEFAULT '',
    priority    VARCHAR(10)  NOT NULL DEFAULT 'medium'
                CHECK (priority IN ('low', 'medium', 'high', 'critical')),
    status      VARCHAR(15)  NOT NULL DEFAULT 'open'
                CHECK (status IN ('open', 'in_progress', 'resolved', 'closed')),
    created_at  TIMESTAMPTZ  NOT NULL DEFAULT now(),
    updated_at  TIMESTAMPTZ  NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS comments (
    id          SERIAL PRIMARY KEY,
    incident_id INTEGER      NOT NULL REFERENCES incidents(id) ON DELETE CASCADE,
    user_id     INTEGER      NOT NULL REFERENCES users(id)     ON DELETE RESTRICT,
    comment     TEXT         NOT NULL,
    created_at  TIMESTAMPTZ  NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_incidents_status   ON incidents(status);
CREATE INDEX IF NOT EXISTS idx_comments_incident  ON comments(incident_id);

-- Datos iniciales de ejemplo (solo si la tabla está vacía)
INSERT INTO users (name, email)
SELECT * FROM (VALUES ('Administrador', 'admin@servicedesk.local'),
                      ('Técnico Soporte', 'soporte@servicedesk.local'),
                      ('Usuario Demo', 'demo@servicedesk.local')) v
WHERE NOT EXISTS (SELECT 1 FROM users);

INSERT INTO incidents (title, description, priority, status)
SELECT * FROM (VALUES
  ('No funciona la impresora de la 2ª planta', 'Atasco de papel recurrente', 'medium', 'open'),
  ('Caída de la VPN', 'Varios usuarios no pueden conectarse desde casa', 'high', 'in_progress'),
  ('Solicitud de nuevo portátil', 'Alta de empleado nuevo', 'low', 'resolved')) v
WHERE NOT EXISTS (SELECT 1 FROM incidents);
