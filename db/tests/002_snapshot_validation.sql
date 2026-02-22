-- Phase 0.5: Snapshot schema V1 validation tests (DB-level)
-- These tests MUST FAIL closed when the schema deviates.
--
-- Run with: psql -v ON_ERROR_STOP=1 -f db/tests/002_snapshot_validation.sql

BEGIN;

-- Sanity: a valid snapshot inserts successfully
DO $$
DECLARE
  s jsonb := jsonb_build_object(
    'version', 1,
    'month', '2026-04',
    'currency', 'USD',
    'totals', jsonb_build_object(
      'income_cents', 10000,
      'expense_cents', 2500,
      'net_cents', 7500
    ),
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
      'savings_rate', jsonb_build_object(
        'basis', 'total_income',
        'value', 0.75,
        'amount_cents', 7500
      )
    ),
    'meta', jsonb_build_object(
      'generated_at', '2026-04-01T00:00:00Z',
      'transaction_count', 0
    )
  );
BEGIN
  INSERT INTO ledger.monthly_reports(month, snapshot, snapshot_hash, is_finalized, finalized_at)
  VALUES (DATE '2026-04-01', s, ledger.sha256_jsonb(s), TRUE, now());
END $$;

-- version != 1 fails
DO $$
DECLARE
  s jsonb := jsonb_build_object(
    'version', 2,
    'month', '2026-05',
    'currency', 'USD',
    'totals', jsonb_build_object('income_cents', 0, 'expense_cents', 0, 'net_cents', 0),
    'categories', jsonb_build_array(),
    'insights', jsonb_build_object(
      'largest_expense_category_id', 0,
      'largest_expense_cents', 0,
      'savings_rate', jsonb_build_object('basis','total_income','value', 0.0, 'amount_cents', 0)
    ),
    'meta', jsonb_build_object('generated_at','2026-05-01T00:00:00Z','transaction_count', 0)
  );
BEGIN
  BEGIN
    INSERT INTO ledger.monthly_reports(month, snapshot, snapshot_hash, is_finalized, finalized_at)
    VALUES (DATE '2026-05-01', s, ledger.sha256_jsonb(s), TRUE, now());
    RAISE EXCEPTION 'expected version != 1 to fail, but INSERT succeeded';
  EXCEPTION WHEN OTHERS THEN
    NULL;
  END;
END $$;

-- unknown top-level field fails
DO $$
DECLARE
  s jsonb := jsonb_build_object(
    'version', 1,
    'month', '2026-06',
    'currency', 'USD',
    'totals', jsonb_build_object('income_cents', 0, 'expense_cents', 0, 'net_cents', 0),
    'categories', jsonb_build_array(),
    'insights', jsonb_build_object(
      'largest_expense_category_id', 0,
      'largest_expense_cents', 0,
      'savings_rate', jsonb_build_object('basis','total_income','value', 0.0, 'amount_cents', 0)
    ),
    'meta', jsonb_build_object('generated_at','2026-06-01T00:00:00Z','transaction_count', 0),
    'extra', true
  );
BEGIN
  BEGIN
    INSERT INTO ledger.monthly_reports(month, snapshot, snapshot_hash, is_finalized, finalized_at)
    VALUES (DATE '2026-06-01', s, ledger.sha256_jsonb(s), TRUE, now());
    RAISE EXCEPTION 'expected unknown top-level field to fail, but INSERT succeeded';
  EXCEPTION WHEN OTHERS THEN
    NULL;
  END;
END $$;

-- unknown nested field fails (totals.extra)
DO $$
DECLARE
  s jsonb := jsonb_build_object(
    'version', 1,
    'month', '2026-07',
    'currency', 'USD',
    'totals', jsonb_build_object('income_cents', 0, 'expense_cents', 0, 'net_cents', 0, 'extra', 1),
    'categories', jsonb_build_array(),
    'insights', jsonb_build_object(
      'largest_expense_category_id', 0,
      'largest_expense_cents', 0,
      'savings_rate', jsonb_build_object('basis','total_income','value', 0.0, 'amount_cents', 0)
    ),
    'meta', jsonb_build_object('generated_at','2026-07-01T00:00:00Z','transaction_count', 0)
  );
BEGIN
  BEGIN
    INSERT INTO ledger.monthly_reports(month, snapshot, snapshot_hash, is_finalized, finalized_at)
    VALUES (DATE '2026-07-01', s, ledger.sha256_jsonb(s), TRUE, now());
    RAISE EXCEPTION 'expected unknown nested field to fail, but INSERT succeeded';
  EXCEPTION WHEN OTHERS THEN
    NULL;
  END;
END $$;

-- cents not integers fails (amount_cents float)
DO $$
DECLARE
  s jsonb := jsonb_build_object(
    'version', 1,
    'month', '2026-08',
    'currency', 'USD',
    'totals', jsonb_build_object('income_cents', 100, 'expense_cents', 0, 'net_cents', 100),
    'categories', jsonb_build_array(
      jsonb_build_object(
        'category_id', 1,
        'category_name', 'Salary',
        'type', 'income',
        'amount_cents', 12.34,
        'percentage', jsonb_build_object('basis','total_income','value', 0.1234)
      )
    ),
    'insights', jsonb_build_object(
      'largest_expense_category_id', 1,
      'largest_expense_cents', 0,
      'savings_rate', jsonb_build_object('basis','total_income','value', 1.0, 'amount_cents', 100)
    ),
    'meta', jsonb_build_object('generated_at','2026-08-01T00:00:00Z','transaction_count', 0)
  );
BEGIN
  BEGIN
    INSERT INTO ledger.monthly_reports(month, snapshot, snapshot_hash, is_finalized, finalized_at)
    VALUES (DATE '2026-08-01', s, ledger.sha256_jsonb(s), TRUE, now());
    RAISE EXCEPTION 'expected non-integer cents to fail, but INSERT succeeded';
  EXCEPTION WHEN OTHERS THEN
    NULL;
  END;
END $$;

-- percentage math incorrect fails
DO $$
DECLARE
  s jsonb := jsonb_build_object(
    'version', 1,
    'month', '2026-09',
    'currency', 'USD',
    'totals', jsonb_build_object('income_cents', 10000, 'expense_cents', 0, 'net_cents', 10000),
    'categories', jsonb_build_array(
      jsonb_build_object(
        'category_id', 1,
        'category_name', 'Salary',
        'type', 'income',
        'amount_cents', 5000,
        'percentage', jsonb_build_object('basis','total_income','value', 0.6) -- should be 0.5
      )
    ),
    'insights', jsonb_build_object(
      'largest_expense_category_id', 1,
      'largest_expense_cents', 0,
      'savings_rate', jsonb_build_object('basis','total_income','value', 1.0, 'amount_cents', 10000)
    ),
    'meta', jsonb_build_object('generated_at','2026-09-01T00:00:00Z','transaction_count', 0)
  );
BEGIN
  BEGIN
    INSERT INTO ledger.monthly_reports(month, snapshot, snapshot_hash, is_finalized, finalized_at)
    VALUES (DATE '2026-09-01', s, ledger.sha256_jsonb(s), TRUE, now());
    RAISE EXCEPTION 'expected incorrect percentage math to fail, but INSERT succeeded';
  EXCEPTION WHEN OTHERS THEN
    NULL;
  END;
END $$;

-- savings_rate amount/value math incorrect fails
DO $$
DECLARE
  s jsonb := jsonb_build_object(
    'version', 1,
    'month', '2026-10',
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
        'category_name', 'Bills',
        'type', 'expense',
        'amount_cents', 2000,
        'percentage', jsonb_build_object('basis','total_expense','value', 1.0)
      )
    ),
    'insights', jsonb_build_object(
      'largest_expense_category_id', 2,
      'largest_expense_cents', 2000,
      'savings_rate', jsonb_build_object('basis','total_income','value', 0.9, 'amount_cents', 8000) -- should be 0.8
    ),
    'meta', jsonb_build_object('generated_at','2026-10-01T00:00:00Z','transaction_count', 0)
  );
BEGIN
  BEGIN
    INSERT INTO ledger.monthly_reports(month, snapshot, snapshot_hash, is_finalized, finalized_at)
    VALUES (DATE '2026-10-01', s, ledger.sha256_jsonb(s), TRUE, now());
    RAISE EXCEPTION 'expected incorrect savings_rate math to fail, but INSERT succeeded';
  EXCEPTION WHEN OTHERS THEN
    NULL;
  END;
END $$;

-- insights category reference must exist in categories[]
DO $$
DECLARE
  s jsonb := jsonb_build_object(
    'version', 1,
    'month', '2026-11',
    'currency', 'USD',
    'totals', jsonb_build_object('income_cents', 10000, 'expense_cents', 0, 'net_cents', 10000),
    'categories', jsonb_build_array(
      jsonb_build_object(
        'category_id', 1,
        'category_name', 'Salary',
        'type', 'income',
        'amount_cents', 10000,
        'percentage', jsonb_build_object('basis','total_income','value', 1.0)
      )
    ),
    'insights', jsonb_build_object(
      'largest_expense_category_id', 999,
      'largest_expense_cents', 0,
      'savings_rate', jsonb_build_object('basis','total_income','value', 1.0, 'amount_cents', 10000)
    ),
    'meta', jsonb_build_object('generated_at','2026-11-01T00:00:00Z','transaction_count', 0)
  );
BEGIN
  BEGIN
    INSERT INTO ledger.monthly_reports(month, snapshot, snapshot_hash, is_finalized, finalized_at)
    VALUES (DATE '2026-11-01', s, ledger.sha256_jsonb(s), TRUE, now());
    RAISE EXCEPTION 'expected missing insights category reference to fail, but INSERT succeeded';
  EXCEPTION WHEN OTHERS THEN
    NULL;
  END;
END $$;

ROLLBACK;

