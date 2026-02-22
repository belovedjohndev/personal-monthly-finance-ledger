-- Phase 3: reporting domain must avoid recomputing finalized months.
-- report_writer may read only minimal status fields to decide whether to compute a snapshot.

GRANT SELECT (month, is_finalized, finalized_at) ON ledger.monthly_reports TO report_writer;

