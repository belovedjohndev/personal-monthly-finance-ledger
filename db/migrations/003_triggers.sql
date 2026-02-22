-- Phase 0.3 / Phase 1: Triggers enforcing append-only & finalization immutability

CREATE OR REPLACE FUNCTION ledger.forbid_transactions_mutation()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
  RAISE EXCEPTION 'transactions is append-only: % is forbidden', TG_OP
    USING ERRCODE = '0LP01';
END;
$$;

DROP TRIGGER IF EXISTS trg_forbid_transactions_update ON ledger.transactions;
CREATE TRIGGER trg_forbid_transactions_update
BEFORE UPDATE ON ledger.transactions
FOR EACH ROW
EXECUTE FUNCTION ledger.forbid_transactions_mutation();

DROP TRIGGER IF EXISTS trg_forbid_transactions_delete ON ledger.transactions;
CREATE TRIGGER trg_forbid_transactions_delete
BEFORE DELETE ON ledger.transactions
FOR EACH ROW
EXECUTE FUNCTION ledger.forbid_transactions_mutation();

CREATE OR REPLACE FUNCTION ledger.forbid_update_finalized_monthly_reports()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
  IF OLD.is_finalized THEN
    RAISE EXCEPTION 'monthly_reports is immutable after finalization'
      USING ERRCODE = '0LP02';
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_forbid_update_finalized_monthly_reports ON ledger.monthly_reports;
CREATE TRIGGER trg_forbid_update_finalized_monthly_reports
BEFORE UPDATE ON ledger.monthly_reports
FOR EACH ROW
EXECUTE FUNCTION ledger.forbid_update_finalized_monthly_reports();

