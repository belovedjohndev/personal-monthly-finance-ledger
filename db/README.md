## Database (Phase 0/1)

This project uses **PostgreSQL** as the authoritative source of truth.

### Invariants (enforced at DB level)

- **`transactions` is append-only**: no UPDATE/DELETE permitted, and triggers reject them even for privileged roles.
- **`monthly_reports` finalized rows are immutable**: no UPDATE permitted after finalization.
- **Reports are snapshots**: `monthly_reports.snapshot` is stored as JSONB and validated by DB constraints/triggers.
- **Tamper-evident**: `monthly_reports.snapshot_hash` must match the DB-computed SHA-256 of the stored snapshot.
- **Least privilege roles**: runtime roles are restricted via GRANT/REVOKE and verified by DB tests.

### Prerequisites

- `psql` available on PATH
- A PostgreSQL instance you can connect to

### Environment

Create `db/.env` (not committed; see `db/env.example`):

```text
PGHOST=localhost
PGPORT=55432
PGDATABASE=finance_ledger
PGUSER=postgres
PGPASSWORD=postgres
```

### Apply migrations

Run (PowerShell):

```powershell
.\scripts\db-reset.ps1
.\scripts\db-up.ps1
.\scripts\db-migrate.ps1
```

### Run DB invariant tests

Run (PowerShell):

```powershell
.\scripts\db-test.ps1
```

### Roles

- **`read_only`**: SELECT only on ledger tables.
- **`ledger_writer`**: INSERT only on `ledger.transactions` (plus minimal FK REFERENCES required by Postgres).
- **`report_writer`**: INSERT on `ledger.monthly_reports` + UPDATE only on controlled columns; immutable after finalization.

### Local Postgres without Docker

If Docker Engine is not available, `.\scripts\db-up.ps1` automatically falls back
to a **local Postgres cluster** stored under `db/pgdata/`.

### Files

- **`db/migrations/`**: ordered SQL migrations (run in filename order)
- **`db/tests/`**: DB-level invariant tests (SQL)
- **`scripts/`**: PowerShell entrypoints for migration + test execution

## Reporting (Phase 3)

DB support for reporting/finalization:

- **`ledger.categories.kind`** (`income` / `expense`) is required and immutable.
- **`ledger.finalize_monthly_report(month, snapshot, finalized_at)`** is the *single* DB entrypoint for persisting + finalizing a monthly snapshot.
- Finalization is one-way and idempotent; finalized rows cannot be updated.
