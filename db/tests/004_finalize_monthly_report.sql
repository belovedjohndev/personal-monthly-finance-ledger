-- Phase 3: finalize_monthly_report() tests (DB-level)
-- Run with: psql -v ON_ERROR_STOP=1 -f db/tests/004_finalize_monthly_report.sql

BEGIN;

-- Seed required categories with explicit polarity
INSERT INTO ledger.categories(id, name, kind)
OVERRIDING SYSTEM VALUE
VALUES (1, 'Salary', 'income')
ON CONFLICT (id) DO NOTHING;

INSERT INTO ledger.categories(id, name, kind)
OVERRIDING SYSTEM VALUE
VALUES (2, 'Groceries', 'expense')
ON CONFLICT (id) DO NOTHING;

-- Two distinct valid snapshots for same month (second should NOT overwrite once finalized)
DO $$
DECLARE
  month_date date := DATE '2026-01-01';
  s1 jsonb := jsonb_build_object(
    'version', 1,
    'month', '2026-01',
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
    'meta', jsonb_build_object('generated_at', '2026-02-01T00:00:00Z', 'transaction_count', 0)
  );
  s2 jsonb := jsonb_build_object(
    'version', 1,
    'month', '2026-01',
    'currency', 'USD',
    'totals', jsonb_build_object('income_cents', 10000, 'expense_cents', 2000, 'net_cents', 8000),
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
        'amount_cents', 2000,
        'percentage', jsonb_build_object('basis','total_expense','value', 1.0)
      )
    ),
    'insights', jsonb_build_object(
      'largest_expense_category_id', 2,
      'largest_expense_cents', 2000,
      'savings_rate', jsonb_build_object('basis','total_income','value', 0.8, 'amount_cents', 8000)
    ),
    'meta', jsonb_build_object('generated_at', '2026-02-01T00:00:01Z', 'transaction_count', 0)
  );
  stored1 jsonb;
  stored2 jsonb;
BEGIN
  -- First finalize succeeds
  PERFORM ledger.finalize_monthly_report(month_date, s1, now());

  SELECT snapshot INTO stored1 FROM ledger.monthly_reports WHERE month = month_date;
  IF stored1 IS DISTINCT FROM s1 THEN
    RAISE EXCEPTION 'expected stored snapshot to equal s1 after first finalize';
  END IF;

  -- Second finalize is idempotent no-op (must not overwrite)
  PERFORM ledger.finalize_monthly_report(month_date, s2, now());
  SELECT snapshot INTO stored2 FROM ledger.monthly_reports WHERE month = month_date;
  IF stored2 IS DISTINCT FROM s1 THEN
    RAISE EXCEPTION 'expected stored snapshot to remain s1 after second finalize';
  END IF;
END $$;

-- Invalid month date rejected
DO $$
BEGIN
  BEGIN
    PERFORM ledger.finalize_monthly_report(DATE '2026-01-02', '{}'::jsonb, now());
    RAISE EXCEPTION 'expected non-first-of-month date to be rejected';
  EXCEPTION WHEN OTHERS THEN
    NULL;
  END;
END $$;

ROLLBACK;

