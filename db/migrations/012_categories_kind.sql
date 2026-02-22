-- Phase 3 prerequisite: Category polarity is explicit and immutable (Option A)
--
-- Transaction amounts are unsigned. Income vs expense is derived ONLY from category.kind.
-- category.kind must never change for an existing category id.

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_type t JOIN pg_namespace n ON n.oid = t.typnamespace
                 WHERE n.nspname = 'ledger' AND t.typname = 'category_kind') THEN
    CREATE TYPE ledger.category_kind AS ENUM ('income', 'expense');
  END IF;
END
$$;

ALTER TABLE ledger.categories
  ADD COLUMN IF NOT EXISTS kind ledger.category_kind;

-- Fail loudly if existing rows exist without an explicit kind.
ALTER TABLE ledger.categories
  ALTER COLUMN kind SET NOT NULL;

