## Reporting Domain (Phase 3)

This directory contains the **explicit user action** flow that generates a monthly snapshot and finalizes it.

### Requirements enforced

- Snapshot is generated deterministically using Phase 2 aggregation (pure, no IO)
- Snapshot shape/math is validated by DB constraints on insert
- Snapshot hash is computed by DB (`ledger.sha256_jsonb`)
- Finalization is **one-way** and **idempotent**
- Finalization happens via a single DB function call: `ledger.finalize_monthly_report(...)`
- The reporting flow **must not** recompute finalized months (checked before aggregation)

### CLI

Use:

```powershell
node .\reporting\finalize-month.js --month 2026-01 --currency USD
```

Environment variables used by the CLI:

- `PGHOST`, `PGPORT`, `PGDATABASE`, `PGUSER`, `PGPASSWORD`

