-- Phase 1: Ensure pgcrypto lives in the locked-down ledger schema (not public).
-- This avoids reliance on USAGE on schema public.

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pgcrypto') THEN
    EXECUTE 'ALTER EXTENSION pgcrypto SET SCHEMA ledger';
  ELSE
    EXECUTE 'CREATE EXTENSION pgcrypto WITH SCHEMA ledger';
  END IF;
END
$$;

