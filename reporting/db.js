import pg from 'pg';

const { Pool } = pg;

export function makePool() {
  // Uses PG* env vars by default.
  return new Pool({
    max: 1
  });
}

export async function withClient(pool, fn) {
  const client = await pool.connect();
  try {
    return await fn(client);
  } finally {
    client.release();
  }
}

export async function inTransaction(client, fn) {
  await client.query('BEGIN');
  try {
    const res = await fn();
    await client.query('COMMIT');
    return res;
  } catch (e) {
    try {
      await client.query('ROLLBACK');
    } catch {
      // ignore rollback failure
    }
    throw e;
  }
}

