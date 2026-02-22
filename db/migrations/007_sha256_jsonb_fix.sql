-- Phase 1: Fix sha256_jsonb to use pgcrypto.digest(bytea, text) deterministically.
-- Some Postgres builds expose digest only for (bytea, text); this avoids relying on (text, text).

CREATE OR REPLACE FUNCTION ledger.sha256_jsonb(input jsonb)
RETURNS bytea
LANGUAGE sql
IMMUTABLE
AS $$
  SELECT digest(convert_to(input::text, 'utf8'), 'sha256');
$$;

