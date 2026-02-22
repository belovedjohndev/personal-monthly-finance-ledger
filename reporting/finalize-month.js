import { makePool, withClient, inTransaction } from './db.js';
import { aggregateMonthlySnapshotV1 } from '../aggregation/snapshotV1.js';

function usage() {
  return [
    'Usage:',
    '  node reporting/finalize-month.js --month YYYY-MM --currency USD',
    '',
    'Uses PG* environment variables for DB connection.'
  ].join('\n');
}

function parseArgs(argv) {
  const args = { month: null, currency: null };
  for (let i = 2; i < argv.length; i++) {
    const a = argv[i];
    if (a === '--month') args.month = argv[++i];
    else if (a === '--currency') args.currency = argv[++i];
    else if (a === '--help' || a === '-h') return { help: true };
    else throw new Error(`Unknown arg: ${a}\n\n${usage()}`);
  }
  if (!args.month || !args.currency) throw new Error(`Missing required args.\n\n${usage()}`);
  return args;
}

function monthToFirstDay(monthYYYYMM) {
  if (!/^\d{4}-(0[1-9]|1[0-2])$/.test(monthYYYYMM)) {
    throw new Error('month must be YYYY-MM');
  }
  return `${monthYYYYMM}-01`;
}

function isoNow() {
  // Deterministic within a run is not required; DB schema allows any ISO-8601 timestamp string.
  return new Date().toISOString();
}

async function loadCategories(client) {
  const { rows } = await client.query(
    `SELECT id, name, kind
     FROM ledger.categories
     WHERE is_active = true
     ORDER BY id ASC`
  );
  return rows.map((r) => ({ id: Number(r.id), name: r.name, kind: r.kind }));
}

async function loadTransactionsForMonth(client, monthYYYYMM) {
  const start = `${monthYYYYMM}-01`;
  // Next month boundary computed in SQL to avoid JS date quirks.
  const { rows } = await client.query(
    `SELECT occurred_on::text AS occurred_on, amount_cents::bigint AS amount_cents, category_id::bigint AS category_id
     FROM ledger.transactions
     WHERE occurred_on >= $1::date
       AND occurred_on < (date_trunc('month', $1::date)::date + interval '1 month')
     ORDER BY id ASC`,
    [start]
  );
  return rows.map((r) => ({
    occurred_on: r.occurred_on,
    amount_cents: Number(r.amount_cents),
    category_id: Number(r.category_id)
  }));
}

async function isMonthFinalized(client, monthYYYYMM) {
  const monthDate = monthToFirstDay(monthYYYYMM);
  const { rows } = await client.query(
    `SELECT is_finalized
     FROM ledger.monthly_reports
     WHERE month = $1::date`,
    [monthDate]
  );
  return rows.length ? rows[0].is_finalized === true : false;
}

async function finalizeMonth({ month, currency }) {
  const pool = makePool();
  try {
    return await withClient(pool, async (client) => {
      return await inTransaction(client, async () => {
        // Guard: never recompute finalized months.
        if (await isMonthFinalized(client, month)) {
          return { status: 'already_finalized' };
        }

        const categories = await loadCategories(client);
        const transactions = await loadTransactionsForMonth(client, month);

        const snapshotJsonText = aggregateMonthlySnapshotV1({
          month,
          currency,
          generated_at: isoNow(),
          categories,
          transactions
        });

        // Persist + finalize via DB function (hash computed in DB).
        await client.query(
          `SELECT ledger.finalize_monthly_report($1::date, $2::jsonb, now())`,
          [monthToFirstDay(month), snapshotJsonText]
        );

        return { status: 'finalized' };
      });
    });
  } finally {
    await pool.end();
  }
}

async function main() {
  const parsed = parseArgs(process.argv);
  if (parsed.help) {
    process.stdout.write(`${usage()}\n`);
    process.exit(0);
  }

  const res = await finalizeMonth(parsed);
  process.stdout.write(`${res.status}\n`);
}

main().catch((e) => {
  process.stderr.write(`${e && e.stack ? e.stack : String(e)}\n`);
  process.exit(1);
});

