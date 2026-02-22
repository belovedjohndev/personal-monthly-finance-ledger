/**
 * Phase 2 Aggregation Domain
 * Pure, deterministic functions only. No IO. No persistence.
 *
 * Snapshot Schema V1 (authoritative) output:
 * {
 *   version: 1,
 *   month: "YYYY-MM",
 *   currency: "ISO4217",
 *   totals: { income_cents, expense_cents, net_cents },
 *   categories: [ ... ],
 *   insights: { largest_expense_category_id, largest_expense_cents, savings_rate: { basis, value, amount_cents } },
 *   meta: { generated_at, transaction_count }
 * }
 */

/**
 * @typedef {{ id: number, name: string, kind: 'income'|'expense' }} CategoryRow
 * @typedef {{ occurred_on: string, amount_cents: number, category_id: number }} TransactionRow
 */

function assert(condition, msg) {
  if (!condition) throw new Error(msg);
}

function isInteger(n) {
  return Number.isInteger(n);
}

function jsonEscapeString(s) {
  // Minimal JSON string escape (sufficient for deterministic output)
  return s
    .replace(/\\/g, '\\\\')
    .replace(/"/g, '\\"')
    .replace(/\u0008/g, '\\b')
    .replace(/\u000c/g, '\\f')
    .replace(/\n/g, '\\n')
    .replace(/\r/g, '\\r')
    .replace(/\t/g, '\\t');
}

function jsonString(s) {
  return `"${jsonEscapeString(s)}"`;
}

function parseMonthStart(monthYYYYMM) {
  assert(typeof monthYYYYMM === 'string', 'month must be a string YYYY-MM');
  assert(/^\d{4}-(0[1-9]|1[0-2])$/.test(monthYYYYMM), 'month must match YYYY-MM');
  const [y, m] = monthYYYYMM.split('-').map((x) => Number(x));
  // UTC to avoid locale/DST.
  return new Date(Date.UTC(y, m - 1, 1, 0, 0, 0, 0));
}

function addMonthsUtc(d, months) {
  return new Date(Date.UTC(d.getUTCFullYear(), d.getUTCMonth() + months, 1, 0, 0, 0, 0));
}

function dateStringToUtcMidnight(dateYYYYMMDD) {
  assert(typeof dateYYYYMMDD === 'string', 'occurred_on must be a string YYYY-MM-DD');
  assert(/^\d{4}-\d{2}-\d{2}$/.test(dateYYYYMMDD), 'occurred_on must match YYYY-MM-DD');
  const [y, m, day] = dateYYYYMMDD.split('-').map((x) => Number(x));
  const d = new Date(Date.UTC(y, m - 1, day, 0, 0, 0, 0));
  // Normalize / validate
  const check = `${d.getUTCFullYear()}-${String(d.getUTCMonth() + 1).padStart(2, '0')}-${String(d.getUTCDate()).padStart(2, '0')}`;
  assert(check === dateYYYYMMDD, `occurred_on is not a valid calendar date: ${dateYYYYMMDD}`);
  return d;
}

/**
 * Convert a rational number numerator/denominator into an exact finite decimal string in [0,1],
 * or throw if it is not finitely representable in base-10.
 *
 * This is required because DB validation enforces exact equality:
 *   value * denom_cents = amount_cents
 *
 * @param {bigint} numerator
 * @param {bigint} denominator
 * @returns {string} finite decimal string (e.g. "0", "0.75", "1")
 */
function exactDecimalRatio(numerator, denominator) {
  assert(denominator >= 0n, 'denominator must be >= 0');
  assert(numerator >= 0n, 'numerator must be >= 0');
  if (denominator === 0n) {
    assert(numerator === 0n, 'ratio with denominator 0 requires numerator 0');
    return '0';
  }
  if (numerator === 0n) return '0';
  if (numerator === denominator) return '1';
  assert(numerator <= denominator, 'ratio must be <= 1');

  // Reduce fraction a/b by gcd
  const g = gcd(numerator, denominator);
  let a = numerator / g;
  let b = denominator / g;

  // b must have no prime factors other than 2 and 5 to terminate in base-10.
  while (b % 2n === 0n) b /= 2n;
  while (b % 5n === 0n) b /= 5n;
  assert(b === 1n, 'percentage is not finitely representable as a decimal; snapshot must fail');

  // Produce decimal by long division to exact finite length.
  // We know it terminates, so loop bound is safe.
  const ten = 10n;
  let rem = a;
  let digits = '';
  const b0 = denominator / g;
  rem = a;
  while (rem !== 0n) {
    rem *= ten;
    const digit = rem / b0;
    digits += digit.toString();
    rem = rem % b0;
    // Safety: should terminate; cap at a reasonable max to avoid infinite loops if bug.
    assert(digits.length <= 64, 'internal error: decimal expansion too long');
  }

  // Strip trailing zeros (shouldn’t exist after exact division, but harmless)
  digits = digits.replace(/0+$/, '');
  return digits.length ? `0.${digits}` : '0';
}

function gcd(a, b) {
  let x = a < 0n ? -a : a;
  let y = b < 0n ? -b : b;
  while (y !== 0n) {
    const t = x % y;
    x = y;
    y = t;
  }
  return x;
}

/**
 * Build Snapshot Schema V1 for a given month.
 *
 * @param {{
 *  month: string,
 *  currency: string,
 *  generated_at: string,
 *  categories: CategoryRow[],
 *  transactions: TransactionRow[],
 * }} input
 */
export function aggregateMonthlySnapshotV1(input) {
  assert(input && typeof input === 'object', 'input is required');
  const { month, currency, generated_at, categories, transactions } = input;

  const monthStart = parseMonthStart(month);
  const monthEnd = addMonthsUtc(monthStart, 1);

  assert(typeof currency === 'string' && /^[A-Z]{3}$/.test(currency), 'currency must be ISO 4217 (e.g. USD)');
  assert(typeof generated_at === 'string', 'generated_at must be an ISO-8601 timestamp string');
  // Format is enforced at DB; here we only ensure it's a string.

  assert(Array.isArray(categories), 'categories must be an array');
  assert(Array.isArray(transactions), 'transactions must be an array');

  /** @type {Map<number, CategoryRow>} */
  const categoriesById = new Map();
  for (const c of categories) {
    assert(c && typeof c === 'object', 'category must be an object');
    assert(isInteger(c.id) && c.id > 0, 'category.id must be a positive integer');
    assert(typeof c.name === 'string' && c.name.length > 0, 'category.name must be a non-empty string');
    assert(c.kind === 'income' || c.kind === 'expense', `category.kind must be 'income' or 'expense' for category ${c.id}`);
    assert(!categoriesById.has(c.id), `duplicate category id: ${c.id}`);
    categoriesById.set(c.id, c);
  }
  assert(categoriesById.size > 0, 'categories must be non-empty');

  // Filter transactions to month and validate transaction invariants.
  /** @type {TransactionRow[]} */
  const monthTxns = [];
  for (const t of transactions) {
    assert(t && typeof t === 'object', 'transaction must be an object');
    assert(typeof t.occurred_on === 'string', 'transaction.occurred_on must be a YYYY-MM-DD string');
    assert(isInteger(t.amount_cents) && t.amount_cents > 0, 'transaction.amount_cents must be a positive integer (unsigned)');
    assert(isInteger(t.category_id) && t.category_id > 0, 'transaction.category_id must be a positive integer');
    assert(categoriesById.has(t.category_id), `transaction references unknown category_id: ${t.category_id}`);

    const d = dateStringToUtcMidnight(t.occurred_on);
    if (d >= monthStart && d < monthEnd) {
      monthTxns.push(t);
    }
  }

  // Sum per category
  /** @type {Map<number, bigint>} */
  const sumByCategory = new Map();
  for (const cId of categoriesById.keys()) sumByCategory.set(cId, 0n);
  for (const t of monthTxns) {
    sumByCategory.set(t.category_id, (sumByCategory.get(t.category_id) || 0n) + BigInt(t.amount_cents));
  }

  let incomeTotal = 0n;
  let expenseTotal = 0n;
  for (const [cId, c] of categoriesById.entries()) {
    const amt = sumByCategory.get(cId) || 0n;
    if (c.kind === 'income') incomeTotal += amt;
    else expenseTotal += amt;
  }

  const net = incomeTotal - expenseTotal;
  assert(net >= 0n, 'net_cents would be negative; snapshot must fail (savings_rate.amount_cents must be >= 0)');

  // Build categories array deterministically by category_id ascending.
  const orderedCats = [...categoriesById.values()].sort((a, b) => a.id - b.id);
  const categoriesOut = [];
  for (const c of orderedCats) {
    const amount = sumByCategory.get(c.id) || 0n;
    const basis = c.kind === 'income' ? 'total_income' : 'total_expense';
    const denom = c.kind === 'income' ? incomeTotal : expenseTotal;
    const valueStr = exactDecimalRatio(amount, denom);
    categoriesOut.push({
      category_id: c.id,
      category_name: c.name,
      type: c.kind,
      amount_cents: amount,
      percentage: {
        basis,
        value: valueStr,
      },
    });
  }

  // insights: largest expense category
  const expenseCats = orderedCats.filter((c) => c.kind === 'expense');
  assert(expenseCats.length > 0, 'at least one expense category is required to compute largest_expense_category_id');
  let largestExpenseId = expenseCats[0].id;
  let largestExpenseAmt = sumByCategory.get(largestExpenseId) || 0n;
  for (const c of expenseCats) {
    const amt = sumByCategory.get(c.id) || 0n;
    if (amt > largestExpenseAmt || (amt === largestExpenseAmt && c.id < largestExpenseId)) {
      largestExpenseId = c.id;
      largestExpenseAmt = amt;
    }
  }

  // savings_rate
  const savingsAmount = net; // income - expense
  const savingsValueStr = exactDecimalRatio(savingsAmount, incomeTotal);

  // Build deterministic JSON text with exact integer/decimal representations (no JS Number rounding).
  const parts = [];
  parts.push('{');
  parts.push('"version":1');
  parts.push(',"month":', jsonString(month));
  parts.push(',"currency":', jsonString(currency));
  parts.push(',"totals":{');
  parts.push('"income_cents":', incomeTotal.toString());
  parts.push(',"expense_cents":', expenseTotal.toString());
  parts.push(',"net_cents":', net.toString());
  parts.push('}');
  parts.push(',"categories":[');
  for (let i = 0; i < categoriesOut.length; i++) {
    const cat = categoriesOut[i];
    if (i) parts.push(',');
    parts.push('{');
    parts.push('"category_id":', String(cat.category_id));
    parts.push(',"category_name":', jsonString(cat.category_name));
    parts.push(',"type":', jsonString(cat.type));
    parts.push(',"amount_cents":', cat.amount_cents.toString());
    parts.push(',"percentage":{');
    parts.push('"basis":', jsonString(cat.percentage.basis));
    parts.push(',"value":', cat.percentage.value);
    parts.push('}}');
  }
  parts.push(']');
  parts.push(',"insights":{');
  parts.push('"largest_expense_category_id":', String(largestExpenseId));
  parts.push(',"largest_expense_cents":', largestExpenseAmt.toString());
  parts.push(',"savings_rate":{');
  parts.push('"basis":"total_income"');
  parts.push(',"value":', savingsValueStr);
  parts.push(',"amount_cents":', savingsAmount.toString());
  parts.push('}}');
  parts.push(',"meta":{');
  parts.push('"generated_at":', jsonString(generated_at));
  parts.push(',"transaction_count":', String(monthTxns.length));
  parts.push('}}');

  return parts.join('');
}

