-- Phase 1: Ensure sha256_jsonb calls ledger.digest explicitly (no search_path reliance).

CREATE OR REPLACE FUNCTION ledger.sha256_jsonb(input jsonb)
RETURNS bytea
LANGUAGE sql
IMMUTABLE
AS $$
  SELECT ledger.digest(convert_to(input::text, 'utf8'), 'sha256'::text);
$$;

