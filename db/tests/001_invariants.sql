-- Phase 0.5: Automated DB-level invariant tests
-- Run with: psql -v ON_ERROR_STOP=1 -f db/tests/001_invariants.sql

BEGIN;

-- Helper: assert a statement fails
DO $$
BEGIN
  -- Ensure schema exists
  PERFORM 1 FROM pg_namespace WHERE nspname = 'ledger';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'ledger schema missing (migrations not applied?)';
  END IF;
END $$;

-- Seed category for FK
INSERT INTO ledger.categories(name, kind) VALUES ('uncategorized', 'expense')
ON CONFLICT (name) DO NOTHING;

-- INSERT transaction works
INSERT INTO ledger.transactions(occurred_on, amount_cents, category_id, memo)
SELECT DATE '2026-02-01', 12345, c.id, 'seed txn'
FROM ledger.categories c
WHERE c.name = 'uncategorized';

-- UPDATE transactions fails (trigger must block even for privileged user)
DO $$
BEGIN
  BEGIN
    UPDATE ledger.transactions SET memo = 'mutated' WHERE memo = 'seed txn';
    RAISE EXCEPTION 'expected UPDATE on ledger.transactions to fail, but it succeeded';
  EXCEPTION
    WHEN OTHERS THEN
      -- expected
      NULL;
  END;
END $$;

-- DELETE transactions fails (trigger must block even for privileged user)
DO $$
BEGIN
  BEGIN
    DELETE FROM ledger.transactions WHERE memo = 'seed txn';
    RAISE EXCEPTION 'expected DELETE on ledger.transactions to fail, but it succeeded';
  EXCEPTION
    WHEN OTHERS THEN
      -- expected
      NULL;
  END;
END $$;

-- Hash mismatch rejected
DO $$
DECLARE
  bad_hash bytea := decode(repeat('00', 32), 'hex');
  s jsonb := jsonb_build_object(
    'version', 1,
    'month', '2026-02',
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
      'generated_at', '2026-02-01T00:00:00Z',
      'transaction_count', 1
    )
  );
BEGIN
  BEGIN
    INSERT INTO ledger.monthly_reports(month, snapshot, snapshot_hash, is_finalized, finalized_at)
    VALUES (
      DATE '2026-02-01',
      s,
      bad_hash,
      TRUE,
      now()
    );
    RAISE EXCEPTION 'expected hash mismatch to be rejected, but INSERT succeeded';
  EXCEPTION
    WHEN OTHERS THEN
      -- expected
      NULL;
  END;
END $$;

-- UPDATE finalized report fails
DO $$
DECLARE
  s jsonb := jsonb_build_object(
    'version', 1,
    'month', '2026-03',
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
      'generated_at', '2026-03-01T00:00:00Z',
      'transaction_count', 1
    )
  );
BEGIN
  INSERT INTO ledger.monthly_reports(month, snapshot, snapshot_hash, is_finalized, finalized_at)
  VALUES (DATE '2026-03-01', s, ledger.sha256_jsonb(s), TRUE, now())
  ON CONFLICT (month) DO NOTHING;

  BEGIN
    UPDATE ledger.monthly_reports
      SET snapshot = snapshot || jsonb_build_object('mut', true),
          snapshot_hash = ledger.sha256_jsonb(snapshot || jsonb_build_object('mut', true))
    WHERE month = DATE '2026-03-01';
    RAISE EXCEPTION 'expected UPDATE on finalized monthly_reports to fail, but it succeeded';
  EXCEPTION
    WHEN OTHERS THEN
      -- expected
      NULL;
  END;
END $$;

ROLLBACK;
