-- Phase 3 prerequisite: categories are stable IDs, never deleted, is_active only.
-- Enforce:
-- - No DELETE ever
-- - UPDATE only allowed for is_active (no name/kind/id/created_at changes)

CREATE OR REPLACE FUNCTION ledger.forbid_categories_delete()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
  RAISE EXCEPTION 'categories are never deleted'
    USING ERRCODE = '0LC01';
END;
$$;

DROP TRIGGER IF EXISTS trg_forbid_categories_delete ON ledger.categories;
CREATE TRIGGER trg_forbid_categories_delete
BEFORE DELETE ON ledger.categories
FOR EACH ROW
EXECUTE FUNCTION ledger.forbid_categories_delete();

CREATE OR REPLACE FUNCTION ledger.allow_only_categories_is_active_update()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
  -- Only is_active may change
  IF NEW.id IS DISTINCT FROM OLD.id
     OR NEW.name IS DISTINCT FROM OLD.name
     OR NEW.kind IS DISTINCT FROM OLD.kind
     OR NEW.created_at IS DISTINCT FROM OLD.created_at
  THEN
    RAISE EXCEPTION 'categories are immutable except is_active'
      USING ERRCODE = '0LC02';
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_allow_only_categories_is_active_update ON ledger.categories;
CREATE TRIGGER trg_allow_only_categories_is_active_update
BEFORE UPDATE ON ledger.categories
FOR EACH ROW
EXECUTE FUNCTION ledger.allow_only_categories_is_active_update();

