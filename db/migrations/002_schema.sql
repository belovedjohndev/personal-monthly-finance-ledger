-- Phase 0.2 / Phase 1: DDL with immutability guarantees

-- For SHA-256 hashing (tamper-evident monthly report snapshots)
CREATE EXTENSION IF NOT EXISTS pgcrypto;

CREATE SCHEMA IF NOT EXISTS ledger;

REVOKE ALL ON SCHEMA ledger FROM PUBLIC;
GRANT USAGE ON SCHEMA ledger TO read_only, ledger_writer, report_writer;

-- Deterministic SHA-256 hash of jsonb using jsonb's canonical text representation.
CREATE OR REPLACE FUNCTION ledger.sha256_jsonb(input jsonb)
RETURNS bytea
LANGUAGE sql
IMMUTABLE
AS $$
  SELECT digest(input::text, 'sha256');
$$;

CREATE TABLE IF NOT EXISTS ledger.categories (
  id            BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  name          TEXT NOT NULL UNIQUE,
  is_active     BOOLEAN NOT NULL DEFAULT TRUE,
  created_at    TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Append-only transactions (enforced by permissions + triggers in later migration)
CREATE TABLE IF NOT EXISTS ledger.transactions (
  id            BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  occurred_on   DATE NOT NULL,
  amount_cents  BIGINT NOT NULL,
  category_id   BIGINT NOT NULL REFERENCES ledger.categories(id),
  memo          TEXT NULL,
  created_at    TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Monthly report snapshots (not a live view)
CREATE TABLE IF NOT EXISTS ledger.monthly_reports (
  id             BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  month          DATE NOT NULL,
  snapshot       JSONB NOT NULL,
  snapshot_hash  BYTEA NOT NULL,
  is_finalized   BOOLEAN NOT NULL DEFAULT FALSE,
  finalized_at   TIMESTAMPTZ NULL,
  created_at     TIMESTAMPTZ NOT NULL DEFAULT now(),

  CONSTRAINT monthly_reports_month_is_first_day
    CHECK (date_trunc('month', month)::date = month),

  CONSTRAINT monthly_reports_one_row_per_month
    UNIQUE (month),

  CONSTRAINT monthly_reports_finalized_requires_timestamp
    CHECK ((NOT is_finalized) OR (finalized_at IS NOT NULL)),

  CONSTRAINT monthly_reports_hash_matches_snapshot
    CHECK (snapshot_hash = ledger.sha256_jsonb(snapshot))
);

-- Fail-closed object privileges
REVOKE ALL ON ALL TABLES IN SCHEMA ledger FROM PUBLIC;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA ledger FROM PUBLIC;

-- read_only (SELECT only)
GRANT SELECT ON ledger.transactions, ledger.categories, ledger.monthly_reports TO read_only;

-- ledger_writer (INSERT only on transactions)
GRANT INSERT ON ledger.transactions TO ledger_writer;
GRANT USAGE, SELECT ON SEQUENCE ledger.transactions_id_seq TO ledger_writer;

-- report_writer (INSERT + controlled UPDATE on monthly_reports)
GRANT INSERT ON ledger.monthly_reports TO report_writer;
GRANT USAGE, SELECT ON SEQUENCE ledger.monthly_reports_id_seq TO report_writer;
GRANT UPDATE (snapshot, snapshot_hash, is_finalized, finalized_at) ON ledger.monthly_reports TO report_writer;

