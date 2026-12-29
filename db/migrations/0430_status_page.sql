-- The public status page: how each part of jwallet is doing, how it did on
-- each day, and what staff said about it when it was not fine. Nothing here
-- is about a person, and all of it except who wrote an update is public.
USE jwallet;

CREATE SCHEMA IF NOT EXISTS status;

-- Where each part stands now, by the last check. The streaks keep one odd
-- reading from changing what the page says.
CREATE TABLE IF NOT EXISTS status.components (
  name       STRING PRIMARY KEY,
  level      STRING NOT NULL DEFAULT 'OPERATIONAL' CHECK (level IN ('OPERATIONAL', 'DEGRADED', 'OUTAGE')),
  since      TIMESTAMPTZ NOT NULL DEFAULT now(),
  -- The level of the last checks in a row, and how many said so.
  reading    STRING NOT NULL DEFAULT 'OPERATIONAL' CHECK (reading IN ('OPERATIONAL', 'DEGRADED', 'OUTAGE')),
  streak     INT8 NOT NULL DEFAULT 0,
  -- What the last check found, for staff.
  causes     STRING[] NOT NULL DEFAULT ARRAY[],
  checked_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Seconds spent at each level, per UTC day. Time nobody measured is simply
-- missing, so a day that adds up to less than 86400 says so.
CREATE TABLE IF NOT EXISTS status.component_days (
  component        STRING NOT NULL,
  day              DATE NOT NULL,
  operational_secs INT8 NOT NULL DEFAULT 0 CHECK (operational_secs >= 0),
  degraded_secs    INT8 NOT NULL DEFAULT 0 CHECK (degraded_secs >= 0),
  outage_secs      INT8 NOT NULL DEFAULT 0 CHECK (outage_secs >= 0),
  PRIMARY KEY (component, day)
);

CREATE TABLE IF NOT EXISTS status.incidents (
  id          UUID PRIMARY KEY,
  kind        STRING NOT NULL CHECK (kind IN ('INCIDENT', 'MAINTENANCE')),
  title       STRING NOT NULL,
  level       STRING NOT NULL CHECK (level IN ('OPERATIONAL', 'DEGRADED', 'OUTAGE')),
  stage       STRING NOT NULL CHECK (stage IN (
                'INVESTIGATING', 'IDENTIFIED', 'MONITORING', 'RESOLVED', 'SCHEDULED', 'COMPLETED')),
  components  STRING[] NOT NULL,
  -- Opened by the checks. They stop touching it once a person has written.
  automatic   BOOL NOT NULL DEFAULT false,
  created_by  UUID REFERENCES ops.operators (id),
  -- For maintenance, when it is planned.
  starts_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
  ends_at     TIMESTAMPTZ,
  resolved_at TIMESTAMPTZ,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  CONSTRAINT maintenance_has_an_end CHECK (kind = 'INCIDENT' OR ends_at > starts_at),
  CONSTRAINT resolved_when_over CHECK ((resolved_at IS NOT NULL) = (stage IN ('RESOLVED', 'COMPLETED'))),
  INDEX incidents_newest (starts_at DESC, id)
);
CREATE INDEX IF NOT EXISTS incidents_open ON status.incidents (starts_at) WHERE resolved_at IS NULL;

CREATE TABLE IF NOT EXISTS status.incident_updates (
  id          UUID PRIMARY KEY,
  incident_id UUID NOT NULL REFERENCES status.incidents (id),
  stage       STRING NOT NULL,
  body        STRING NOT NULL,
  -- NULL when the checks wrote it.
  operator_id UUID REFERENCES ops.operators (id),
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  INDEX incident_updates_by_incident (incident_id, created_at)
);

GRANT USAGE ON SCHEMA status TO ruby_core;
GRANT SELECT, INSERT, UPDATE ON ALL TABLES IN SCHEMA status TO ruby_core;

-- The checks ask the money monitor's own views (0181), which hold no personal data.
GRANT USAGE ON SCHEMA monitoring TO ruby_core;
GRANT SELECT ON ALL TABLES IN SCHEMA monitoring TO ruby_core;

-- The ops console shows staff what the checks found. (Everything else on the page it gets like anyone else.)
GRANT USAGE ON SCHEMA status TO ops_reader;
GRANT SELECT ON status.components TO ops_reader;
