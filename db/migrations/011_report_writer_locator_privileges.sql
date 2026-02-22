-- Phase 1: Minimal locator privileges for controlled UPDATE on monthly_reports.
--
-- Postgres requires SELECT privilege on columns referenced in WHERE clauses.
-- report_writer performs controlled UPDATEs keyed by month, so it needs SELECT on month.
-- This does NOT grant SELECT on the snapshot or other report contents.

GRANT SELECT (month) ON ledger.monthly_reports TO report_writer;

