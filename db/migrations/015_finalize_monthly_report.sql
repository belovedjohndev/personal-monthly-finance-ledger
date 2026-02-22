-- Phase 3: Reporting Domain (DB support)
-- Persist snapshot + hash and finalize in a single transaction.
-- Idempotent and one-way:
-- - If month is already finalized, no-op (do not change past data)
-- - If month exists and is not finalized, update snapshot/hash and finalize

CREATE OR REPLACE FUNCTION ledger.finalize_monthly_report(
  p_month date,
  p_snapshot jsonb,
  p_finalized_at timestamptz DEFAULT now()
)
RETURNS void
LANGUAGE plpgsql
AS $$
BEGIN
  -- Enforce month is first day (matches table constraint)
  IF date_trunc('month', p_month)::date <> p_month THEN
    RAISE EXCEPTION 'month must be first day of month' USING ERRCODE = '0LR01';
  END IF;

  -- Try insert as finalized (one-way). If it already exists, fall through.
  BEGIN
    INSERT INTO ledger.monthly_reports(month, snapshot, snapshot_hash, is_finalized, finalized_at)
    VALUES (p_month, p_snapshot, ledger.sha256_jsonb(p_snapshot), TRUE, p_finalized_at);
    RETURN;
  EXCEPTION
    WHEN unique_violation THEN
      NULL;
  END;

  -- If row exists and is not finalized, update and finalize.
  -- If row is already finalized, trigger will raise SQLSTATE 0LP02 -> treat as idempotent no-op.
  BEGIN
    UPDATE ledger.monthly_reports
      SET snapshot = p_snapshot,
          snapshot_hash = ledger.sha256_jsonb(p_snapshot),
          is_finalized = TRUE,
          finalized_at = COALESCE(finalized_at, p_finalized_at)
    WHERE month = p_month;
  EXCEPTION
    WHEN SQLSTATE '0LP02' THEN
      -- already finalized => immutable and idempotent
      NULL;
  END;
END;
$$;

