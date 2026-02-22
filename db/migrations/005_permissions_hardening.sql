-- Phase 1: Permissions hardening (fail-closed)
--
-- Goals:
-- - Only known roles can CONNECT to the database (PUBLIC revoked earlier)
-- - Only report_writer can EXECUTE snapshot/hash validator functions required by constraints

DO $$
BEGIN
  EXECUTE format('GRANT CONNECT ON DATABASE %I TO read_only, ledger_writer, report_writer', current_database());
END
$$;

-- Fail-closed function execution
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA ledger FROM PUBLIC;

-- Required for inserting/updating monthly_reports (CHECK constraints call these)
GRANT EXECUTE ON FUNCTION ledger.sha256_jsonb(jsonb) TO report_writer;
GRANT EXECUTE ON FUNCTION ledger.validate_monthly_report_snapshot(jsonb) TO report_writer;
GRANT EXECUTE ON FUNCTION ledger.jsonb_has_exact_keys(jsonb, text[]) TO report_writer;

