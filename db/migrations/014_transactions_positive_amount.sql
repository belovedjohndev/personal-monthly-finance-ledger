-- Phase 3 prerequisite: transaction amounts are always positive integers (unsigned magnitude only)

ALTER TABLE ledger.transactions
  DROP CONSTRAINT IF EXISTS transactions_amount_cents_positive;

ALTER TABLE ledger.transactions
  ADD CONSTRAINT transactions_amount_cents_positive
  CHECK (amount_cents > 0);

