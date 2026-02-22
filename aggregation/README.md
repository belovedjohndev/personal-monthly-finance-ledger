## Aggregation Domain (Phase 2)

This directory contains **pure, deterministic** aggregation logic.

### Constraints (enforced by code)

- No IO, no DB access, no persistence
- Deterministic output for the same inputs
- Input: category rows + transaction rows
- Output: **Snapshot Schema V1** JSON (exact shape)
- Category polarity is authoritative:
  - `category.kind = "income"` contributes to income totals
  - `category.kind = "expense"` contributes to expense totals
- `transactions.amount_cents` is always a positive integer (magnitude only)
- Fail loudly on invalid/missing polarity or mathematically impossible percent representation

### Files

- `snapshotV1.js`: `aggregateMonthlySnapshotV1(input)` returns **JSON text** (not a JS object) to preserve exact integer/decimal representations.
- `snapshotV1.test.js`: pure unit tests (run with `npm test`)

### Returned value

`aggregateMonthlySnapshotV1(input)` returns a **string containing valid JSON** whose shape matches Snapshot Schema V1 exactly.

This avoids JavaScript number precision issues for:

- very large cent values (Postgres `bigint` range)
- exact decimal percentage values required by DB validation

