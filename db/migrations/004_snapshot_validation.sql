-- Phase 0.4 / Phase 1: Snapshot JSON schema validation
--
-- IMPORTANT:
-- This function is intentionally strict and should be updated ONLY to match the
-- authoritative snapshot schema. Do not loosen checks once set.
--
-- Snapshot schema V1 is enforced exactly:
-- - version must equal 1
-- - no extra fields at any level
-- - all money values are integer cents (no floats)
-- - percentage math must match (via cross-multiply)
-- - savings_rate math must match
-- - insights must reference a category present in categories[]

CREATE OR REPLACE FUNCTION ledger.jsonb_has_exact_keys(obj jsonb, expected_keys text[])
RETURNS boolean
LANGUAGE sql
IMMUTABLE
AS $$
  SELECT
    jsonb_typeof(obj) = 'object'
    AND COALESCE(
      (SELECT array_agg(k ORDER BY k) FROM jsonb_object_keys(obj) AS k),
      ARRAY[]::text[]
    ) = COALESCE(
      (SELECT array_agg(e ORDER BY e) FROM unnest(expected_keys) AS e),
      ARRAY[]::text[]
    );
$$;

CREATE OR REPLACE FUNCTION ledger.validate_monthly_report_snapshot(s jsonb)
RETURNS boolean
LANGUAGE plpgsql
IMMUTABLE
AS $$
DECLARE
  v_income numeric;
  v_expense numeric;
  v_net numeric;

  v_savings_amount numeric;
  v_savings_value numeric;

  v_txn_count numeric;
  v_largest_exp_cat_id numeric;
  v_largest_exp_cents numeric;

  month_str text;
  currency_str text;
  generated_at_str text;

  cat jsonb;
  pct jsonb;
  cat_amount numeric;
  cat_pct_value numeric;
  denom numeric;
  pct_basis text;

  cat_id numeric;
  cat_type text;

  has_largest_exp_cat boolean := false;
BEGIN
  -- Root object: exact keys
  IF NOT ledger.jsonb_has_exact_keys(
    s,
    ARRAY['version','month','currency','totals','categories','insights','meta']
  ) THEN
    RETURN FALSE;
  END IF;

  -- version: integer == 1
  IF jsonb_typeof(s->'version') <> 'number' THEN
    RETURN FALSE;
  END IF;
  BEGIN
    IF ((s->'version')::text)::numeric <> 1 OR mod(((s->'version')::text)::numeric, 1) <> 0 THEN
      RETURN FALSE;
    END IF;
  EXCEPTION WHEN OTHERS THEN
    RETURN FALSE;
  END;

  -- month: string YYYY-MM
  IF jsonb_typeof(s->'month') <> 'string' THEN
    RETURN FALSE;
  END IF;
  month_str := s->>'month';
  IF month_str !~ '^\d{4}-(0[1-9]|1[0-2])$' THEN
    RETURN FALSE;
  END IF;
  BEGIN
    -- Ensure it parses and normalizes correctly
    IF to_char(to_date(month_str || '-01', 'YYYY-MM-DD'), 'YYYY-MM') <> month_str THEN
      RETURN FALSE;
    END IF;
  EXCEPTION WHEN OTHERS THEN
    RETURN FALSE;
  END;

  -- currency: ISO 4217 code (format)
  IF jsonb_typeof(s->'currency') <> 'string' THEN
    RETURN FALSE;
  END IF;
  currency_str := s->>'currency';
  IF currency_str !~ '^[A-Z]{3}$' THEN
    RETURN FALSE;
  END IF;

  -- totals: exact keys + integer cents
  IF NOT ledger.jsonb_has_exact_keys(
    s->'totals',
    ARRAY['income_cents','expense_cents','net_cents']
  ) THEN
    RETURN FALSE;
  END IF;
  IF jsonb_typeof(s->'totals'->'income_cents') <> 'number'
     OR jsonb_typeof(s->'totals'->'expense_cents') <> 'number'
     OR jsonb_typeof(s->'totals'->'net_cents') <> 'number'
  THEN
    RETURN FALSE;
  END IF;
  BEGIN
    v_income := ((s->'totals'->'income_cents')::text)::numeric;
    v_expense := ((s->'totals'->'expense_cents')::text)::numeric;
    v_net := ((s->'totals'->'net_cents')::text)::numeric;
  EXCEPTION WHEN OTHERS THEN
    RETURN FALSE;
  END;
  IF mod(v_income, 1) <> 0 OR v_income < 0 OR v_income > 9223372036854775807 THEN
    RETURN FALSE;
  END IF;
  IF mod(v_expense, 1) <> 0 OR v_expense < 0 OR v_expense > 9223372036854775807 THEN
    RETURN FALSE;
  END IF;
  IF mod(v_net, 1) <> 0 OR v_net < -9223372036854775808 OR v_net > 9223372036854775807 THEN
    RETURN FALSE;
  END IF;
  IF v_net <> (v_income - v_expense) THEN
    RETURN FALSE;
  END IF;

  -- categories: array of exact objects
  IF jsonb_typeof(s->'categories') <> 'array' THEN
    RETURN FALSE;
  END IF;

  -- insights: exact keys + integer cents + required references
  IF NOT ledger.jsonb_has_exact_keys(
    s->'insights',
    ARRAY['largest_expense_category_id','largest_expense_cents','savings_rate']
  ) THEN
    RETURN FALSE;
  END IF;
  IF jsonb_typeof(s->'insights'->'largest_expense_category_id') <> 'number'
     OR jsonb_typeof(s->'insights'->'largest_expense_cents') <> 'number'
  THEN
    RETURN FALSE;
  END IF;
  BEGIN
    v_largest_exp_cat_id := ((s->'insights'->'largest_expense_category_id')::text)::numeric;
    v_largest_exp_cents := ((s->'insights'->'largest_expense_cents')::text)::numeric;
  EXCEPTION WHEN OTHERS THEN
    RETURN FALSE;
  END;
  IF mod(v_largest_exp_cat_id, 1) <> 0 THEN
    RETURN FALSE;
  END IF;
  IF mod(v_largest_exp_cents, 1) <> 0 OR v_largest_exp_cents < 0 OR v_largest_exp_cents > 9223372036854775807 THEN
    RETURN FALSE;
  END IF;

  -- savings_rate: exact keys + math
  IF NOT ledger.jsonb_has_exact_keys(
    s->'insights'->'savings_rate',
    ARRAY['basis','value','amount_cents']
  ) THEN
    RETURN FALSE;
  END IF;
  IF jsonb_typeof(s->'insights'->'savings_rate'->'basis') <> 'string'
     OR jsonb_typeof(s->'insights'->'savings_rate'->'value') <> 'number'
     OR jsonb_typeof(s->'insights'->'savings_rate'->'amount_cents') <> 'number'
  THEN
    RETURN FALSE;
  END IF;
  IF (s->'insights'->'savings_rate'->>'basis') <> 'total_income' THEN
    RETURN FALSE;
  END IF;
  BEGIN
    v_savings_value := ((s->'insights'->'savings_rate'->'value')::text)::numeric;
    v_savings_amount := ((s->'insights'->'savings_rate'->'amount_cents')::text)::numeric;
  EXCEPTION WHEN OTHERS THEN
    RETURN FALSE;
  END;
  IF v_savings_value < 0 OR v_savings_value > 1 THEN
    RETURN FALSE;
  END IF;
  IF mod(v_savings_amount, 1) <> 0 OR v_savings_amount < 0 OR v_savings_amount > 9223372036854775807 THEN
    RETURN FALSE;
  END IF;
  -- savings_rate.amount_cents == income - expense (== net)
  IF v_savings_amount <> (v_income - v_expense) THEN
    RETURN FALSE;
  END IF;
  -- savings_rate.value matches amount / income (cross-multiply)
  IF v_income = 0 THEN
    -- If income is 0, the schema requires amount_cents >= 0 and amount = income-expense implies expense=0 and amount=0.
    IF v_expense <> 0 OR v_savings_amount <> 0 OR v_savings_value <> 0 THEN
      RETURN FALSE;
    END IF;
  ELSE
    IF (v_savings_value * v_income) <> v_savings_amount THEN
      RETURN FALSE;
    END IF;
  END IF;

  -- meta: exact keys
  IF NOT ledger.jsonb_has_exact_keys(
    s->'meta',
    ARRAY['generated_at','transaction_count']
  ) THEN
    RETURN FALSE;
  END IF;
  IF jsonb_typeof(s->'meta'->'generated_at') <> 'string'
     OR jsonb_typeof(s->'meta'->'transaction_count') <> 'number'
  THEN
    RETURN FALSE;
  END IF;
  generated_at_str := s->'meta'->>'generated_at';
  IF generated_at_str !~ '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d+)?(Z|[+\-]\d{2}:\d{2})$' THEN
    RETURN FALSE;
  END IF;
  BEGIN
    PERFORM generated_at_str::timestamptz;
  EXCEPTION WHEN OTHERS THEN
    RETURN FALSE;
  END;

  BEGIN
    v_txn_count := ((s->'meta'->'transaction_count')::text)::numeric;
  EXCEPTION WHEN OTHERS THEN
    RETURN FALSE;
  END;
  IF mod(v_txn_count, 1) <> 0 OR v_txn_count < 0 OR v_txn_count > 9223372036854775807 THEN
    RETURN FALSE;
  END IF;

  -- Validate category entries + percentage math
  FOR cat IN SELECT value FROM jsonb_array_elements(s->'categories') AS value LOOP
    IF NOT ledger.jsonb_has_exact_keys(
      cat,
      ARRAY['category_id','category_name','type','amount_cents','percentage']
    ) THEN
      RETURN FALSE;
    END IF;

    IF jsonb_typeof(cat->'category_id') <> 'number'
       OR jsonb_typeof(cat->'category_name') <> 'string'
       OR jsonb_typeof(cat->'type') <> 'string'
       OR jsonb_typeof(cat->'amount_cents') <> 'number'
       OR jsonb_typeof(cat->'percentage') <> 'object'
    THEN
      RETURN FALSE;
    END IF;

    cat_type := cat->>'type';
    IF cat_type NOT IN ('income','expense') THEN
      RETURN FALSE;
    END IF;

    BEGIN
      cat_id := ((cat->'category_id')::text)::numeric;
      cat_amount := ((cat->'amount_cents')::text)::numeric;
    EXCEPTION WHEN OTHERS THEN
      RETURN FALSE;
    END;
    IF mod(cat_id, 1) <> 0 THEN
      RETURN FALSE;
    END IF;
    IF mod(cat_amount, 1) <> 0 OR cat_amount < 0 OR cat_amount > 9223372036854775807 THEN
      RETURN FALSE;
    END IF;

    pct := cat->'percentage';
    IF NOT ledger.jsonb_has_exact_keys(pct, ARRAY['basis','value']) THEN
      RETURN FALSE;
    END IF;
    IF jsonb_typeof(pct->'basis') <> 'string' OR jsonb_typeof(pct->'value') <> 'number' THEN
      RETURN FALSE;
    END IF;
    pct_basis := pct->>'basis';
    IF pct_basis NOT IN ('total_income','total_expense') THEN
      RETURN FALSE;
    END IF;
    BEGIN
      cat_pct_value := ((pct->'value')::text)::numeric;
    EXCEPTION WHEN OTHERS THEN
      RETURN FALSE;
    END;
    IF cat_pct_value < 0 OR cat_pct_value > 1 THEN
      RETURN FALSE;
    END IF;

    IF pct_basis = 'total_income' THEN
      denom := v_income;
    ELSE
      denom := v_expense;
    END IF;

    -- percentage.value MUST match amount_cents / denom (cross-multiply)
    IF denom = 0 THEN
      IF cat_amount <> 0 OR cat_pct_value <> 0 THEN
        RETURN FALSE;
      END IF;
    ELSE
      IF (cat_pct_value * denom) <> cat_amount THEN
        RETURN FALSE;
      END IF;
    END IF;

    -- insights reference existence
    IF cat_id = v_largest_exp_cat_id THEN
      has_largest_exp_cat := true;
    END IF;
  END LOOP;

  IF NOT has_largest_exp_cat THEN
    RETURN FALSE;
  END IF;

  RETURN TRUE;
END;
$$;

ALTER TABLE ledger.monthly_reports
  DROP CONSTRAINT IF EXISTS monthly_reports_snapshot_schema_valid;

ALTER TABLE ledger.monthly_reports
  ADD CONSTRAINT monthly_reports_snapshot_schema_valid
  CHECK (ledger.validate_monthly_report_snapshot(snapshot));

