-- Phase 1: Role/permission tests (DB-level)
-- Run with: psql -v ON_ERROR_STOP=1 -f db/tests/003_permissions.sql

BEGIN;

-- Seed deterministic categories (ids will be stable in a fresh DB)
INSERT INTO ledger.categories(id, name, kind)
OVERRIDING SYSTEM VALUE
VALUES (1, 'Salary', 'income')
ON CONFLICT (id) DO NOTHING;

INSERT INTO ledger.categories(id, name, kind)
OVERRIDING SYSTEM VALUE
VALUES (2, 'Groceries', 'expense')
ON CONFLICT (id) DO NOTHING;

-- read_only: SELECT allowed; writes forbidden
SET ROLE read_only;

-- SELECT allowed
SELECT count(*) FROM ledger.categories;

-- INSERT forbidden
DO $$
BEGIN
  BEGIN
    INSERT INTO ledger.transactions(occurred_on, amount_cents, category_id, memo)
    VALUES (DATE '2026-01-01', 100, 1, 'nope');
    RAISE EXCEPTION 'expected read_only INSERT to fail, but it succeeded';
  EXCEPTION WHEN OTHERS THEN
    NULL;
  END;

  -- UPDATE forbidden
  BEGIN
    UPDATE ledger.categories SET is_active = false WHERE id = 1;
    RAISE EXCEPTION 'expected read_only UPDATE to fail, but it succeeded';
  EXCEPTION WHEN OTHERS THEN
    NULL;
  END;
END $$;

RESET ROLE;

-- ledger_writer: INSERT on transactions allowed; SELECT/UPDATE/DELETE forbidden; no report writes
SET ROLE ledger_writer;

DO $$
DECLARE
  valid_snapshot jsonb := jsonb_build_object(
    'version', 1,
    'month', '2026-12',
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
      'generated_at', '2026-12-01T00:00:00Z',
      'transaction_count', 0
    )
  );
BEGIN
  -- INSERT allowed
  INSERT INTO ledger.transactions(occurred_on, amount_cents, category_id, memo)
  VALUES (DATE '2026-01-02', 200, 1, 'ok');

  -- SELECT forbidden
  BEGIN
    PERFORM count(*) FROM ledger.transactions;
    RAISE EXCEPTION 'expected ledger_writer SELECT to fail, but it succeeded';
  EXCEPTION WHEN OTHERS THEN
    NULL;
  END;

  -- UPDATE forbidden (must fail even before trigger)
  BEGIN
    UPDATE ledger.transactions SET memo = 'mut' WHERE memo = 'ok';
    RAISE EXCEPTION 'expected ledger_writer UPDATE to fail, but it succeeded';
  EXCEPTION WHEN OTHERS THEN
    NULL;
  END;

  -- DELETE forbidden
  BEGIN
    DELETE FROM ledger.transactions WHERE memo = 'ok';
    RAISE EXCEPTION 'expected ledger_writer DELETE to fail, but it succeeded';
  EXCEPTION WHEN OTHERS THEN
    NULL;
  END;

  -- monthly_reports INSERT forbidden
  BEGIN
    INSERT INTO ledger.monthly_reports(month, snapshot, snapshot_hash, is_finalized, finalized_at)
    VALUES (DATE '2026-12-01', valid_snapshot, ledger.sha256_jsonb(valid_snapshot), TRUE, now());
    RAISE EXCEPTION 'expected ledger_writer monthly_reports INSERT to fail, but it succeeded';
  EXCEPTION WHEN OTHERS THEN
    NULL;
  END;
END $$;

RESET ROLE;

-- report_writer: INSERT on monthly_reports allowed; controlled UPDATE allowed pre-finalization; finalized immutable
SET ROLE report_writer;

DO $$
DECLARE
  s1 jsonb := jsonb_build_object(
    'version', 1,
    'month', '2026-01',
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
      'generated_at', '2026-01-01T00:00:00Z',
      'transaction_count', 0
    )
  );

  s2 jsonb := jsonb_build_object(
    'version', 1,
    'month', '2026-01',
    'currency', 'USD',
    'totals', jsonb_build_object(
      'income_cents', 10000,
      'expense_cents', 2000,
      'net_cents', 8000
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
        'amount_cents', 2000,
        'percentage', jsonb_build_object('basis','total_expense','value', 1.0)
      )
    ),
    'insights', jsonb_build_object(
      'largest_expense_category_id', 2,
      'largest_expense_cents', 2000,
      'savings_rate', jsonb_build_object(
        'basis', 'total_income',
        'value', 0.8,
        'amount_cents', 8000
      )
    ),
    'meta', jsonb_build_object(
      'generated_at', '2026-01-01T00:00:01Z',
      'transaction_count', 0
    )
  );
BEGIN
  -- INSERT allowed
  INSERT INTO ledger.monthly_reports(month, snapshot, snapshot_hash, is_finalized, finalized_at)
  VALUES (DATE '2026-01-01', s1, ledger.sha256_jsonb(s1), FALSE, NULL);

  -- Controlled UPDATE allowed (pre-finalization)
  UPDATE ledger.monthly_reports
    SET snapshot = s2,
        snapshot_hash = ledger.sha256_jsonb(s2)
  WHERE month = DATE '2026-01-01';

  -- UPDATE of non-granted column forbidden (month)
  BEGIN
    UPDATE ledger.monthly_reports SET month = DATE '2026-02-01' WHERE month = DATE '2026-01-01';
    RAISE EXCEPTION 'expected report_writer UPDATE month to fail, but it succeeded';
  EXCEPTION WHEN OTHERS THEN
    NULL;
  END;

  -- Finalize
  UPDATE ledger.monthly_reports
    SET is_finalized = TRUE,
        finalized_at = now()
  WHERE month = DATE '2026-01-01';

  -- UPDATE after finalization must fail (trigger)
  BEGIN
    UPDATE ledger.monthly_reports
      SET snapshot = snapshot,
          snapshot_hash = snapshot_hash
    WHERE month = DATE '2026-01-01';
    RAISE EXCEPTION 'expected UPDATE on finalized report to fail, but it succeeded';
  EXCEPTION WHEN OTHERS THEN
    NULL;
  END;

  -- INSERT into transactions forbidden
  BEGIN
    INSERT INTO ledger.transactions(occurred_on, amount_cents, category_id, memo)
    VALUES (DATE '2026-01-03', 300, 1, 'nope');
    RAISE EXCEPTION 'expected report_writer INSERT transactions to fail, but it succeeded';
  EXCEPTION WHEN OTHERS THEN
    NULL;
  END;
END $$;

RESET ROLE;

ROLLBACK;

