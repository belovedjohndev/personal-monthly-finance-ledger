-- Phase 1: Minimal privileges required for FK enforcement
--
-- transactions.category_id references categories(id). Inserting into transactions requires
-- REFERENCES privilege on the referenced key; this does not grant SELECT/UPDATE/DELETE.

GRANT REFERENCES (id) ON ledger.categories TO ledger_writer;

