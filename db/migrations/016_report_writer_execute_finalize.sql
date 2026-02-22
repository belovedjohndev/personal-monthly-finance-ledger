-- Phase 3: allow report_writer to finalize reports via the single entrypoint function

GRANT EXECUTE ON FUNCTION ledger.finalize_monthly_report(date, jsonb, timestamptz) TO report_writer;

