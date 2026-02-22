-- Phase 1: Lock down pgcrypto functions now that they're in ledger schema.
-- Only report_writer needs digest() (indirectly via sha256_jsonb()) for report inserts/updates.

REVOKE ALL ON FUNCTION ledger.digest(bytea, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION ledger.digest(text, text) FROM PUBLIC;

GRANT EXECUTE ON FUNCTION ledger.digest(bytea, text) TO report_writer;
GRANT EXECUTE ON FUNCTION ledger.digest(text, text) TO report_writer;

