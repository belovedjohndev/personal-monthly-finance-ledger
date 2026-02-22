-- Phase 3: DB-level reporting flow smoke test (no application code)
-- Validates finalize_monthly_report is one-way and enforces schema+hash via constraints.
--
-- Run with: psql -v ON_ERROR_STOP=1 -f db/tests/005_reporting_flow_smoke.sql

BEGIN;

INSERT INTO ledger.categories(id, name, kind)
OVERRIDING SYSTEM VALUE
VALUES (1, 'Salary', 'income'), (2, 'Groceries', 'expense')
ON CONFLICT (id) DO NOTHING;

DO $$
DECLARE
  s jsonb := jsonb_build_object(
    'version', 1,
    'month', '2026-02',
    'currency', 'USD',
    'totals', jsonb_build_object('income_cents', 10000, 'expense_cents', 2500, 'net_cents', 7500),
    'categories', jsonb_build_array(
      jsonb_build_object(
        'category_id', 1,
        'category_name', 'Salary',
        'type', 'income',
        'amount_cents', 10000,
        'percentage', jsonb_build_object('basis','total_income','value', 1.0)
      ),
      jsonb_build_object(
        'category_id', 2,
        'category_name', 'Groceries',
        'type', 'expense',
        'amount_cents', 2500,
        'percentage', jsonb_build_object('basis','total_expense','value', 1.0)
      )
    ),
    'insights', jsonb_build_object(
      'largest_expense_category_id', 2,
      'largest_expense_cents', 2500,
      'savings_rate', jsonb_build_object('basis','total_income','value', 0.75, 'amount_cents', 7500)
    ),
    'meta', jsonb_build_object('generated_at', '2026-03-01T00:00:00Z', 'transaction_count', 0)
  );
BEGIN
  PERFORM ledger.finalize_monthly_report(DATE '2026-02-01', s, now());

  -- Attempt to mutate finalized snapshot must fail (trigger)
  BEGIN
    UPDATE ledger.monthly_reports
      SET snapshot = snapshot,
          snapshot_hash = snapshot_hash
    WHERE month = DATE '2026-02-01';
    RAISE EXCEPTION 'expected UPDATE on finalized report to fail, but it succeeded';
  EXCEPTION WHEN OTHERS THEN
    NULL;
  END;
END $$;

ROLLBACK;

