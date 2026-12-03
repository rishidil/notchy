-- Notchy feedback database (Cloudflare D1). Apply with: npx wrangler d1 execute notchy-feedback --remote --file schema.sql

-- One row per member per day. "member" is a random ID made by the app, not tied to a person.
CREATE TABLE IF NOT EXISTS stats (
  member TEXT NOT NULL,
  day TEXT NOT NULL,
  app TEXT NOT NULL,
  beta INTEGER NOT NULL DEFAULT 0,
  macos TEXT NOT NULL,
  model TEXT NOT NULL,
  chip TEXT,
  cpu_avg REAL,
  cpu_idle REAL,
  cpu_max REAL,
  mem_mb REAL,
  launch_ms REAL,
  efficiency_min REAL,
  usage TEXT NOT NULL DEFAULT '{}',
  errors TEXT NOT NULL DEFAULT '[]',
  received INTEGER NOT NULL,
  PRIMARY KEY (member, day)
);
CREATE INDEX IF NOT EXISTS stats_day ON stats (day);

-- Every report, filed or not. The log and screenshot live only in the GitHub issue.
CREATE TABLE IF NOT EXISTS reports (
  id TEXT PRIMARY KEY,
  member TEXT NOT NULL,
  kind TEXT NOT NULL,
  title TEXT NOT NULL,
  details TEXT NOT NULL,
  app TEXT NOT NULL,
  macos TEXT NOT NULL,
  model TEXT NOT NULL,
  chip TEXT,
  has_log INTEGER NOT NULL,
  has_screenshot INTEGER NOT NULL,
  issue_number INTEGER,
  issue_url TEXT,
  created INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS reports_created ON reports (created);

-- Rate limits. Keys hold a daily-salted hash of the IP address, never the address itself.
CREATE TABLE IF NOT EXISTS limits (
  key TEXT PRIMARY KEY,
  count INTEGER NOT NULL,
  reset INTEGER NOT NULL
);
